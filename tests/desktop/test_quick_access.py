"""Drive Quick Access on a private desktop with local media and fake Omarchy setters."""

import json
import os
import shutil
import subprocess
from urllib.parse import unquote, urlsplit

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
        for name, accent in (("dawn", "#FF7755"), ("night-sky", "#5577FF")):
            theme = self.home / "themes" / name
            theme.mkdir(parents=True)
            (theme / "colors.toml").write_text(f'accent = "{accent}"\ngreen = "#22FF77"')
        shutil.copyfile(self.home / "themes/dawn/colors.toml", current / "theme/colors.toml")
        for helper, script in {
            "theme-list": """
                echo scan >> "$HOME/scans"
                while [ -e "$HOME/refreshing" ]; do sleep 0.02; done
                echo dawn; echo night-sky; echo broken
            """,
            "theme-set": """
                set -e
                echo "$1" >> "$HOME/switches"
                cd "$HOME/.local/state/omarchy/current"
                cp -r "$HOME/themes/$1" next-theme
                mv theme/backgrounds next-theme/
                mv theme "$1-old"
                mv next-theme theme
                echo "$1" > theme.name
                # App retints can outlive the visible switch.
                while [ -d "$HOME" ] && [ ! -e "$HOME/finish" ]; do sleep 0.02; done
            """,
            "theme-bg-set": 'ln -sfn "$1" "$HOME/.local/state/omarchy/current/background"',
        }.items():
            file = self.home / ("omarchy-" + helper)
            file.write_text("#!/bin/sh\n" + script + "\n")
            file.chmod(0o755)
        opener = self.home / "xdg-open"
        opener.write_text('#!/bin/sh\necho "$1" > "$HOME/opened"\n')
        opener.chmod(0o755)
        pictures = self.home / "Pictures"
        nested = pictures / "Screenshots"
        nested.mkdir(parents=True)
        videos = self.home / "Clips #1"
        videos.mkdir()
        self.env["OMARCHY_SCREENRECORD_DIR"] = str(videos)
        demo = ROOT / "docs/images/pleat-demo.webp"
        for path in (pictures / "Screenshot #1.webp", pictures / "other.webp", nested / "City.webp",
                     walls / "a.webp", walls / "b #2.webp"):
            shutil.copyfile(demo, path)
        # Put the last capture outside both the grid and the viewer strip.
        os.utime(nested / "City.webp", (100, 100))
        old = nested / "Old 0.webp"
        shutil.copyfile(demo, old)
        os.utime(old, (1, 1))
        for index in range(1, 6):
            (nested / f"Old {index}.webp").symlink_to(old)
        thin = nested / "Thin.png"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=size=1x2200,format=rgb24",
                        "-frames:v", "1", "-threads", "1", thin], check=True, timeout=5)
        os.utime(thin, (2, 2))
        for index in range(5):
            (walls / f"wall-{index}.webp").symlink_to(demo)
        (current / "background").symlink_to(walls / "a.webp")
        recording = videos / "Recording #1.mp4"
        recording.symlink_to(ROOT / "docs/images/pleat-demo.mp4")
        demo_duration = "0:18"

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
                if (name === "refresh") { provider.refresh(); return "ok" }
                if (name === "theme") return JSON.stringify([provider.catalog.theme,
                    LiveConfig.config.theme.accent, provider.pending])
                if (name === "state") return JSON.stringify([provider.active, !!provider.inhibitor.window,
                    provider.catalog?.screenshots.length, provider.catalog?.theme, provider.catalog?.wallpaper])
                const sheet = panel.popup.currentPage?.panel
                if (name.startsWith("strip-")) {
                    const strip = sheet?.page?.item?.children.find(item => item instanceof ListView)
                    if (!strip?.visible || sheet.progress !== 1) return "waiting"
                    if (name === "strip-state") return JSON.stringify([strip.contentX, strip.contentWidth - strip.width,
                        sheet.page.item.entry.label])
                    keys.mouseWheel(strip, strip.width / 2, strip.height / 2,
                                    name === "strip-start" ? 360 : 0, name === "strip-end" ? -360 : 0, Qt.NoButton)
                    return "ok"
                }
                const right = name === "right" || name.startsWith("right:")
                if (name.startsWith("right:")) name = name.slice(6)
                if (name === "copied") return provider.copied
                if (name === "error") return provider.error
                if (name === "shortcut") { keys.keyClick(Qt.Key_C, Qt.ControlModifier); return "ok" }
                if (name === "focus") return bar.Window.activeFocusItem?.label ?? ""
                if (name === "escape") { keys.keyClick(Qt.Key_Escape); return "ok" }
                function find(item) {
                    if (!item?.visible || !item.enabled) return null
                    if (name === "thin" && item instanceof QuickImage && item.entry?.label === "Thin"
                            && item.status === Image.Ready && item.implicitWidth > 0 && item.implicitHeight > 0)
                        return item
                    if (item instanceof QuickPreview && !item.large && !item.loading && !item.failed
                            && name === "select-loaded:" + item.entry?.label) return item
                    if (name === "poster" && item instanceof QuickPreview && item.entry?.video) return item
                    if (item instanceof PanelButton && item.label.startsWith(name)) return item
                    if (item instanceof SwitchMark && name === "awake") return item
                    for (const child of item.children) {
                        const hit = find(child)
                        if (hit) return hit
                    }
                }
                function decodedEdge(item) {
                    if (item instanceof QuickImage && (item.status === Image.Ready
                            || (item.status === Image.Loading && item.retainWhileLoading)))
                        return Math.max(item.implicitWidth, item.implicitHeight)
                    return Math.max(0, ...item.children.map(decodedEdge))
                }
                function viewer() {
                    return sheet.page.item.children.find(item => item instanceof QuickPreview && item.large)
                }
                if (name === "wrap") {
                    // Check the first frame synchronously, before the decoder can finish.
                    sheet.page.item.stepBy(-1)
                    const image = viewer()
                    return decodedEdge(image) ? image.entry.label : "blank"
                }
                if (name === "return") { keys.keyClick(Qt.Key_Right); return "ok" }
                if (name === "sharp") {
                    const image = viewer()
                    const edge = image?.visible && !image.loading && !image.failed && decodedEdge(image)
                    return edge > 300 && edge <= 640 ? "ready" : "waiting"
                }
                if (name === "thin") {
                    const area = sheet.page.item instanceof QuickViewer ? viewer() : sheet.page.item
                    if (!area || area.loading) return "waiting"
                    const image = find(area)
                    if (!image) return "waiting"
                    const rect = image.mapToItem(image.parent, 0, 0, image.width, image.height)
                    return JSON.stringify([Math.min(rect.width, rect.height), image.implicitWidth * image.implicitHeight])
                }
                const target = name === "bar" || name === "right" ? slot : find(panel.popup.currentPage?.item)
                if (!target || (target !== slot && (sheet?.progress !== 1 || panel.popup.fold !== 1))) return "waiting"
                if (name.startsWith("select-loaded:") && !sheet.page.item.wallpapers && decodedEdge(target) > 300)
                    return "oversized thumbnail"
                if (name === "poster") return target.player ? "player" : target.poster?.duration ?? ""
                if (name === "wall-2") return String(target.mapToItem(sheet, 0, 0).x)
                keys.mouseClick(target, target.width / 2, target.height / 2,
                                right ? Qt.RightButton : Qt.LeftButton)
                if (name.startsWith("select-loaded:")) {
                    // Have pixels ready for the first frame of the transition.
                    const preview = viewer()
                    if (!preview || preview.entry.label !== target.entry.label || preview.failed
                            || !decodedEdge(preview)) return "loading"
                    name = "Set wallpaper"
                    return !sheet.page.item.wallpapers || find(sheet) ? "ready" : "loading"
                }
                return "ok"
            }
        """))
        self.host = self.start("qs", "-n", "-p", ui)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

        def drive(name):
            return self.ipc("drive", name).stdout.strip()

        def click(name):
            self.wait_for(lambda: drive(name) == "ok")

        def check_thin():
            short_edge, pixels = self.wait_for(lambda: (size := drive("thin")) != "waiting" and json.loads(size))
            self.assertGreaterEqual(short_edge, 0.99)
            self.assertLessEqual(pixels, 300 * 300)

        def select_loaded(label):
            selected = self.wait_for(lambda: (state := drive("select-loaded:" + label)) != "waiting" and state)
            self.assertEqual(selected, "ready")

        def paste(mime):
            return subprocess.check_output(["wl-paste", "-n", "-t", mime], env=self.env, timeout=3)

        def check_folder(directory):
            opened = self.home / "opened"
            opened.unlink(missing_ok=True)
            click("Go to folder")
            self.wait_for(lambda: opened.exists() and opened.read_text())
            self.assertEqual(unquote(urlsplit(opened.read_text().strip()).path).rstrip("/"), str(directory))

        click("right")
        click("bar")
        self.wait_for(lambda: json.loads(drive("state")) == [True, True, 9, "dawn", 0])
        click("awake")
        self.assertFalse(json.loads(drive("state"))[0])
        click("Screenshots")
        check_thin()
        click("right:Screenshot #1")
        self.wait_for(lambda: drive("copied") == str(pictures / "Screenshot #1.webp"))
        self.assertEqual(paste("image/webp"), demo.read_bytes())
        select_loaded("Screenshot #1")
        self.wait_for(lambda: drive("sharp") == "ready")
        self.assertEqual(drive("wrap"), "Old 0")
        self.wait_for(lambda: drive("sharp") == "ready")
        click("return")
        self.wait_for(lambda: drive("sharp") == "ready")
        check_folder(pictures)
        click("Next")
        check_folder(nested)
        click("Copy")
        self.wait_for(lambda: drive("copied") == str(nested / "City.webp"))
        click("Next")
        check_thin()
        click("Previous")
        self.wait_for(lambda: drive("sharp") == "ready")
        click("Previous")
        # A late index refresh must not change the target of Copy or Back.
        shutil.copyfile(demo, nested / "New capture.webp")
        click("refresh")
        self.wait_for(lambda: json.loads(drive("state"))[2] == 10)
        click("shortcut")
        self.wait_for(lambda: drive("copied") == str(pictures / "Screenshot #1.webp"))
        click("escape")
        self.assertEqual(drive("focus"), "Screenshot #1")
        click("Back")
        click("Videos")
        self.wait_for(lambda: drive("poster") == demo_duration)
        click("right:Recording")
        self.wait_for(lambda: drive("copied") == str(recording))
        self.assertEqual(paste("text/uri-list").decode().strip(), recording.as_uri())
        click("Recording")
        self.wait_for(lambda: drive("poster") == demo_duration)
        check_folder(videos)
        click("Play")
        click("Pause")
        click("Copy")
        self.wait_for(lambda: drive("copied") == str(recording))
        self.assertEqual(paste("text/uri-list").decode().strip(), recording.as_uri())
        click("Back")
        recording.unlink()
        click("right:Recording")
        self.wait_for(lambda: drive("error") == "Could not copy capture")
        self.assertEqual(drive("copied"), "")
        click("Back")
        self.assertEqual(drive("error"), "")
        click("Theme")
        # Reopening the picker can show cached choices while the index refreshes.
        refreshing = self.home / "refreshing"
        refreshing.touch()
        click("refresh")
        scans = self.home / "scans"
        self.wait_for(lambda: len(scans.read_text().splitlines()) == 3)
        click("Night Sky")
        refreshing.unlink()
        self.wait_for(lambda: json.loads(drive("theme")) == ["night-sky", "#5577FF", "night-sky"])
        click("Broken")
        click("Dawn")
        self.assertEqual(json.loads(drive("theme"))[2], "dawn")
        (self.home / "finish").touch()
        self.wait_for(lambda: json.loads(drive("theme")) == ["dawn", "#FF7755", ""])
        self.assertEqual((self.home / "switches").read_text().splitlines(), ["night-sky", "dawn"])
        click("Broken")
        self.wait_for(lambda: drive("error") == "Could not change theme")
        self.assertEqual(json.loads(drive("theme"))[0], "dawn")
        self.assertEqual(len(scans.read_text().splitlines()), 3)
        click("Back")
        click("Wallpaper")
        click("strip-end")
        self.wait_for(lambda: (state := drive("strip-state")) != "waiting"
                      and (pos := json.loads(state))[0] == pos[1] > 0)
        self.assertEqual(json.loads(drive("strip-state"))[2], "a")
        click("wall-4")
        self.assertEqual(json.loads(drive("strip-state"))[2], "wall-4")
        click("strip-start")
        self.wait_for(lambda: json.loads(drive("strip-state"))[0] == 0)
        self.assertEqual(json.loads(drive("strip-state"))[2], "wall-4")
        before = self.wait_for(lambda: (x := drive("wall-2")) != "waiting" and x)
        select_loaded("wall-1")
        self.assertEqual(drive("wall-2"), before)
        click("b #2")
        click("Set wallpaper")
        self.wait_for(lambda: json.loads(drive("state"))[4] == 1)
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|WARN.*\bqml\b")
