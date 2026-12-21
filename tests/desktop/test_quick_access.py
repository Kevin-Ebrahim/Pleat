"""Drive Quick Access on a private desktop with local media and fake Omarchy setters."""

import json
import shutil

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class QuickAccessTest(SwayTest):
    def test_quick_access(self):
        # VideoOutput needs the OpenGL scene graph, even with software Mesa.
        self.env.pop("QT_QUICK_BACKEND")
        self.env.update(LIBGL_ALWAYS_SOFTWARE="1", QSG_RHI_BACKEND="opengl")
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands: [{widgets: [quick-access]}]
""")
        self.env.update(PATH=f"{self.home}:{self.env['PATH']}", PLEAT_EXECUTABLE=str(ROOT / "pleat"),
                        OMARCHY_PATH=str(self.home))
        current = self.home / ".local/state/omarchy/current"
        walls = current / "theme/backgrounds"
        walls.mkdir(parents=True)
        (current / "theme.name").write_text("dawn")
        for name in ("dawn", "night-sky"):
            theme = self.home / "themes" / name
            theme.mkdir(parents=True)
            (theme / "colors.toml").write_text('accent = "#5577FF"\ngreen = "#22FF77"')
        for helper, script in {
            "theme-list": "echo dawn; echo night-sky",
            "theme-set": 'echo "$1" > "$HOME/.local/state/omarchy/current/theme.name"',
            "theme-bg-set": 'ln -sfn "$1" "$HOME/.local/state/omarchy/current/background"',
        }.items():
            file = self.home / ("omarchy-" + helper)
            file.write_text("#!/bin/sh\n" + script + "\n")
            file.chmod(0o755)
        pictures = self.home / "Pictures"
        pictures.mkdir()
        videos = self.home / "Videos"
        videos.mkdir()
        demo = ROOT / "docs/images/pleat-demo.webp"
        for path in (pictures / "Screenshot #1.webp", pictures / "other.webp",
                     walls / "a.webp", walls / "b #2.webp"):
            shutil.copyfile(demo, path)
        for index in range(5):
            (walls / f"wall-{index}.webp").symlink_to(demo)
        (current / "background").symlink_to(walls / "a.webp")
        (videos / "Recording.mp4").symlink_to(ROOT / "docs/images/pleat-demo.mp4")

        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout, self.env))
        ui = shutil.copytree(ROOT / "ui", self.home / "ui")
        shell = ui / "shell.qml"
        shell.write_text(shell.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                         .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                         .replace('target: "pleat"', """
            target: "pleat"
            function drive(name: string): string {
                const slot = bar.findWidget("quick-access")
                const provider = slot.provider
                if (name === "state") return JSON.stringify([provider.active, !!provider.inhibitor.window,
                    provider.catalog?.screenshots.length, provider.catalog?.theme, provider.catalog?.wallpaper])
                const sheet = panel.popup.currentPage?.panel
                if (name === "focus") return bar.Window.activeFocusItem?.label ?? ""
                if (name === "escape") { keys.keyClick(Qt.Key_Escape); return "ok" }
                function find(item) {
                    if (!item?.visible || !item.enabled) return null
                    if (name === "poster" && item instanceof QuickPreview && item.entry?.video) return item
                    if (item instanceof PanelButton && item.label.startsWith(name)) return item
                    if (item instanceof SwitchMark && name === "awake") return item
                    for (const child of item.children) {
                        const hit = find(child)
                        if (hit) return hit
                    }
                }
                const target = name === "bar" || name === "right" ? slot : find(panel.popup.currentPage?.item)
                if (!target || (target !== slot && (sheet?.progress !== 1 || panel.popup.fold !== 1))) return "waiting"
                if (name === "poster") return target.player ? "player" : target.poster?.duration ?? ""
                if (name === "wall-2") return String(target.mapToItem(sheet, 0, 0).x)
                keys.mouseClick(target, target.width / 2, target.height / 2,
                                name === "right" ? Qt.RightButton : Qt.LeftButton)
                return "ok"
            }
        """))
        self.host = self.start("qs", "-n", "-p", ui)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

        def drive(name):
            return self.ipc("drive", name).stdout.strip()

        def click(name):
            self.wait_for(lambda: drive(name) == "ok")

        click("right")
        click("bar")
        self.wait_for(lambda: json.loads(drive("state")) == [True, True, 1, "dawn", 0])
        click("awake")
        self.assertFalse(json.loads(drive("state"))[0])
        click("Screenshots")
        click("Screenshot #1")
        click("escape")
        self.assertEqual(drive("focus"), "Screenshot #1")
        click("Back")
        click("Videos")
        self.wait_for(lambda: drive("poster") == "0:15")
        click("Recording")
        self.wait_for(lambda: drive("poster") == "0:15")
        click("Play ")
        click("Pause ")
        click("Back")
        click("Back")
        click("Theme")
        click("Night Sky")
        self.wait_for(lambda: json.loads(drive("state"))[3] == "night-sky")
        click("Back")
        click("Wallpaper")
        before = self.wait_for(lambda: (x := drive("wall-2")) != "waiting" and x)
        click("wall-1")
        self.assertEqual(drive("wall-2"), before)
        click("b #2")
        click("Set wallpaper")
        self.wait_for(lambda: json.loads(drive("state"))[4] == 1)
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|WARN.*\bqml\b")
