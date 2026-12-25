"""Exercise real resource samples and panel controls on a private Sway display."""

import json
import shutil

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class ResourceTest(SwayTest):
    def test_grouping_history_and_monitor(self):
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands: [{widgets: [resources, cpu, ram, gpu]}]
defaults: {popup: {duration: 0}}
""")
        # Each link resolves only while its real ranking process is alive.
        reader = self.home / "reader"
        reader.write_text("""#!/bin/sh
if [ "$2" = --apps ]; then ln -sfn "/proc/$$" "$HOME/rank-$3"; fi
exec "$PLEAT_BIN" "$@"
""")
        reader.chmod(0o755)
        self.env.update(PATH=f"{self.home}:{self.env['PATH']}", PLEAT_EXECUTABLE=str(reader),
                        PLEAT_BIN=str(ROOT / "pleat"), OMARCHY_PATH=str(self.home))
        launcher = self.home / "omarchy-launch-tui"
        launcher.write_text('#!/bin/sh\necho "$1" >> "$HOME/launched"\n')
        launcher.chmod(0o755)
        (self.home / "btop").symlink_to(launcher)
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout, self.env))
        ui = shutil.copytree(ROOT / "ui", self.home / "ui")
        shell = ui / "shell.qml"
        shell.write_text(shell.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                         .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                         .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const slot = bar.findWidget("resources")
                const sheet = panel.popup.currentPage?.item
                function find(item, test) {
                    if (!item?.visible) return null
                    if (test(item)) return item
                    for (const child of item.children) {
                        const match = find(child, test)
                        if (match) return match
                    }
                }
                const [kind, value] = action.split(":")
                if (kind === "text") return find(sheet, item => item.text === value) ? "yes" : "no"
                if (kind === "colours") {
                    const colours = slot.provider.colors
                    const keys = ["cpu", "ram", "gpu"]
                    return String(new Set(keys.map(k => colours[k].toString())).size === 3
                        && keys.every(k => Qt.colorEqual(colours[k], bar.findWidget(k).paint.color)))
                }
                if (kind === "thread") {
                    const bar = find(sheet, item => item.index === 0 && Number.isFinite(item.load))
                    if (!bar) return "missing"
                    if (value === "sweep") {
                        if (bar.parent.columns === 1) return "ok"
                        const midpoint = bar.width + bar.parent.spacing / 2
                        for (const direction of [1, -1]) {
                            for (let step = -4; step <= 4; ++step) {
                                const x = midpoint + direction * step
                                keys.mouseMove(bar, x, bar.height / 2)
                                const prefix = step === 0 ? "Thread " : x < midpoint ? "Thread 1 ·" : "Thread 2 ·"
                                if (!find(sheet, item => item.text?.startsWith?.(prefix)))
                                    return "expected " + prefix + " at " + x
                            }
                        }
                        return "ok"
                    }
                    if (value === "leave") {
                        keys.mouseMove(find(sheet, item => item.text === "CPU load"))
                        return find(sheet, item => item.text?.endsWith?.(" threads")) ? "ok" : "waiting"
                    }
                    keys.mouseMove(bar, bar.width / 2, bar.height / 2)
                    return find(sheet, item => item.text === "Thread 1 · " + bar.load + "%") ? "ok" : "waiting"
                }
                if (kind === "icon") return find(sheet, item => item.label === value)?.icon ?? ""
                if (kind === "apps") return find(sheet, item => item.rows?.length > 0) ? "ready" : "waiting"
                if (kind === "launcher") {
                    const button = find(sheet, item => item.label === "Open btop ↗")
                    return String(button.mapToItem(sheet, 0, 0).y)
                }
                if (kind === "bar") {
                    keys.mouseClick(slot, value === "gpu" ? slot.width - 15 : 15, slot.height/2,
                                    value === "right" ? Qt.RightButton : Qt.LeftButton)
                    return "ok"
                }
                if (kind === "dials") {
                    const cpu = find(sheet, item => item.modelData === "cpu")
                    const ram = find(sheet, item => item.modelData === "ram")
                    if (!cpu || !ram) return "missing"
                    if (value === "gap") {
                        keys.mouseMove(ram, -1, ram.height / 2)
                        if (cpu.hovered || !ram.hovered) return "missed gap"
                        keys.mouseClick(ram, -1, ram.height / 2)
                        return "ok"
                    }
                    if (cpu.activeFocusOnTab || !ram.activeFocusOnTab) return "wrong tab stop"
                    ram.forceActiveFocus()
                    keys.keyClick(Qt.Key_Left)
                    if (!cpu.activeFocus || !cpu.current || ram.hovered) return "left"
                    keys.keyClick(Qt.Key_Left)
                    const gpu = find(sheet, item => item.modelData === "gpu")
                    if (!gpu.activeFocus || !gpu.current) return "wrap"
                    keys.keyClick(Qt.Key_Right)
                    return cpu.activeFocus && cpu.current ? "ok" : "right"
                }
                const parent = kind === "mode" ? find(sheet, item => item.modelData === "gpu") : sheet
                const hit = find(parent, item => kind === "dial" ? item.modelData === value
                    : item.label === value && (kind !== "toggle" || item.displayedChecked !== undefined))
                if (!hit) return "missing"
                keys.mouseClick(hit)
                return "ok"
            }
        """))

        def polling():
            return {link.name for link in self.home.glob("rank-*") if link.exists()}

        def launch():
            self.host = self.start("qs", "-n", "-p", ui)
            self.wait_for(lambda: self.ipc("status").returncode == 0)

        def status():
            return json.loads(self.ipc("status").stdout)

        def data():
            return status()["widgets"][0]["resources"]

        def click(action):
            self.assertEqual(self.ipc("drive", action).stdout.strip(), "ok", action)

        def expect(text):
            self.wait_for(lambda: self.ipc("drive", "text:" + text).stdout.strip() == "yes")

        launch()
        self.wait_for(lambda: data()["cpu"] and data()["cpu"]["percent"] is not None)
        self.assertEqual(self.ipc("drive", "colours").stdout.strip(), "true")
        combined, cpu, ram, gpu = [w["resources"] for w in status()["widgets"]]
        for key, solo in zip(("cpu", "ram", "gpu"), (cpu, ram, gpu)):
            self.assertEqual(solo[key], combined[key])
            self.assertEqual(solo["groups"], [[key]])
        self.assertGreater(combined["ram"]["total"], 0)
        click("bar:open")
        expect("CPU load")
        self.wait_for(lambda: self.ipc("drive", "thread").stdout.strip() == "ok")
        click("thread:sweep")
        click("thread:leave")
        click("dials:gap")
        expect("Reclaimable")
        click("dials:keys")
        expect("CPU load")
        click("dial:ram")
        click("tab:Apps")
        self.wait_for(lambda: self.ipc("drive", "apps").stdout.strip() == "ready")
        launcher_y = self.ipc("drive", "launcher").stdout.strip()
        self.assertGreater(float(launcher_y), 0)
        for key, heading in (("gpu", "GPU engine time by app"), ("cpu", "CPU usage by app"),
                             ("ram", "Resident memory by app")):
            click("dial:" + key)
            expect(heading)
            self.wait_for(lambda: polling() == {"rank-" + key})
            self.assertEqual(self.ipc("drive", "launcher").stdout.strip(), launcher_y)
        self.assertEqual(self.ipc("drive", "apps").stdout.strip(), "ready")
        click("tab:History")
        self.wait_for(lambda: not polling())
        click("range:5 minutes")
        self.assertEqual(self.ipc("drive", "icon:Pause").stdout.strip(), "󰏤")
        click("pause:Pause")
        self.assertEqual(self.ipc("drive", "icon:Resume").stdout.strip(), "󰐊")
        click("resume:Resume")
        click("gear:Widget settings")
        click("mode:Solo")
        self.assertEqual(data()["groups"], [["cpu", "ram"], ["gpu"]])
        click("done:Done")
        expect("CPU + RAM")
        click("bar:gpu")
        expect("GPU")
        self.assertEqual(data()["metric"], "gpu")
        click("button:Open btop ↗")
        log = self.home / "launched"
        self.wait_for(lambda: log.exists() and not status()["popup"])
        click("bar:right")
        self.wait_for(lambda: log.read_text().splitlines() == ["btop", "btop"])
        click("bar:open")
        expect("CPU + RAM")
        click("gear:Widget settings")
        click("toggle:Right-click to open btop")
        self.assertFalse(data()["shortcut"])

        self.host.terminate()
        self.host.wait(5)
        launch()
        self.assertEqual(data()["groups"], [["cpu", "ram"], ["gpu"]])
        self.assertFalse(data()["shortcut"])
        click("bar:open")
        expect("CPU + RAM")
        click("gear:Widget settings")
        click("mode:Hide")
        self.assertEqual(data()["groups"], [["cpu", "ram"]])
        click("mode:Group")
        self.assertEqual(data()["groups"], [["cpu", "ram", "gpu"]])
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|WARN.*\bqml\b")
