"""Exercise the real bar against a monitor with synthetic Hyprland windows."""

import json
import shutil
import subprocess
import time

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class WorkspaceTest(SwayTest):
    def setUp(self):
        super().setUp()
        self.layout = self.home / "pleat.yaml"
        self.layout.write_text("islands: []")
        ctl = self.home / "hyprctl"
        ctl.write_text('#!/bin/sh\necho "$*" >> "$HOME/dispatch"\n')
        ctl.chmod(0o755)
        self.env.update(PLEAT_EXECUTABLE=str(ROOT / "pleat"),
                        PLEAT_SNAPSHOT=json.dumps(snapshot(self.layout, self.env)),
                        PATH=f"{self.home}:{self.env['PATH']}")
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        strip = shell / "bar/Workspaces.qml"
        strip.write_text(strip.read_text().replace("Hyprland.workspaces.values", "monitor.list")
                         .replace("Hyprland.dispatch(", "root.monitor.dispatch("))
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("monitor: Hyprland.monitorFor(panel.screen)", "monitor: fake")
                          .replace("id: panel", """
        id: panel
        TestCase { id: pointer; when: false }
        QtObject {
            id: fake
            property int current: 1
            property var activeWorkspace: ({id: current})
            property string focused: ""
            property var fallbacks: []
            function dispatch(command) { fallbacks.push(command) }
            property var occupied: [1, 3, 5]
            property var list: [...occupied, 4, 8, -1].map(id => ({
                id, monitor: id === 8 ? null : fake, urgent: id === 5,
                toplevels: {values: id === 4 ? [] : ["Firefox", "Terminal"].map(app => ({
                    title: app + " " + id, wayland: {appId: app.toLowerCase(), activate: () => fake.focused = app + id}
                }))}
            }))
        }
        """).replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const [op, arg] = action.split(":")
                const strip = bar.children.find(item => item instanceof Workspaces)
                const preview = bar.children.find(item => item instanceof WorkspacePreview)
                const markers = strip.children[0].children.filter(c => c instanceof WorkspaceChip)
                const chip = markers.find(c => c.number === Number(arg))
                if (op === "current") fake.current = Number(arg)
                if (op === "occupied") fake.occupied = JSON.parse(arg)
                if (op === "hover") pointer.mouseMove(chip, 12, 12)
                if (op === "gap") {
                    const hits = []
                    for (let x = 0; x < strip.gap; x++) {
                        pointer.mouseMove(chip, chip.extent + x, 12)
                        hits.push(strip.hoveredChip?.number)
                    }
                    return JSON.stringify(hits)
                }
                if (op === "wheel") pointer.mouseWheel(strip, 15, 15, 0, Number(arg), Qt.NoButton)
                if (op === "touch") strip.scroll(0, Number(arg), Qt.ScrollUpdate)
                if (op === "click") pointer.mouseClick(chip, 12, 12)
                if (op === "enter") pointer.mouseMove(preview, 65, 62)
                if (op === "focus") pointer.mouseClick(preview, 65, 62)
                return JSON.stringify({
                    revision: LiveConfig.revision, ids: strip.ids, fallbacks: fake.fallbacks,
                    labels: markers.map(c => c.label), occupied: markers.filter(c => c.occupied).map(c => c.number),
                    urgent: markers.filter(c => c.urgent).map(c => c.number),
                    active: strip.selected?.number, selectedX: strip.selectionCenter,
                    center: strip.selected?.center, requested: strip.requested,
                    preview: preview.open ? preview.anchor.number : 0, focused: fake.focused
                })
            }
        """))
        self.host = self.start("qs", "-n", "-p", shell)
        self.wait_for(lambda: self.ipc().returncode == 0)

    def ipc(self, action="state"):
        return subprocess.run(["qs", "ipc", "--pid", str(self.host.pid), "call", "pleat", "drive", action],
                              env=self.env, capture_output=True, text=True, timeout=3)

    def drive(self, action="state"):
        result = self.ipc(action)
        self.assertEqual(result.returncode, 0, result.stderr + (self.home / "test.log").read_text())
        return json.loads(result.stdout)

    def configure(self, settings):
        revision = self.drive()["revision"]
        self.layout.write_text(f"islands: []\nbar: {{workspaces: {{{settings}}}}}")
        self.wait_for(lambda: self.drive()["revision"] > revision)

    def tearDown(self):
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign")

    def test_markers_follow_monitor_and_live_settings(self):
        state = self.drive()
        self.assertEqual(state["ids"], [1, 2, 3, 4, 5])
        self.assertEqual(state["occupied"], [1, 3, 5])
        self.assertEqual(state["urgent"], [5])
        self.configure("visibility: occupied, indicator: roman")
        self.wait_for(lambda: self.drive()["labels"] == ["I", "III", "V"])
        self.assertEqual(self.drive("current:7")["ids"], [1, 3, 5, 7])
        self.configure("visibility: dynamic, indicator: kanji")
        self.assertEqual(self.drive()["ids"], [1, 3, 5, 7])
        self.drive("current:3")
        self.wait_for(lambda: self.drive()["labels"] == ["一", "二", "三", "五"])
        self.configure("count: 10, indicator: custom, labels: {1: Code, 3: Web}")
        self.wait_for(lambda: len(self.drive()["labels"]) == 10)
        self.assertEqual(self.drive()["labels"][:3], ["Code", "2", "Web"])
        self.assertEqual(self.drive("current:9")["active"], 9)
        self.drive("occupied:[1,3,5,12]")
        self.wait_for(lambda: 12 in self.drive()["ids"])

    def test_external_switch_supersedes_pending_wheel_destination(self):
        self.assertEqual(self.drive("wheel:-120")["requested"], 2)
        self.assertEqual(self.drive("wheel:-120")["requested"], 3)
        # A delayed acknowledgement of our first command is still part of the burst.
        self.assertEqual(self.drive("current:2")["requested"], 3)
        self.assertEqual(self.drive("current:5")["requested"], 0)
        self.assertEqual(self.drive("wheel:120")["requested"], 4)

    def test_delayed_legacy_fallback_respects_external_switches(self):
        ctl = self.home / "hyprctl"
        ctl.write_text("""#!/bin/sh
while [ -f "$HOME/hold" ]; do sleep .05; done
echo "Invalid dispatcher"
""")
        hold = self.home / "hold"
        hold.touch()
        try:
            self.assertEqual(self.drive("click:3")["requested"], 3)
            self.wait_for(lambda: not self.drive()["requested"])
            self.drive("current:5")
        finally:
            hold.unlink()
        self.assertEqual(self.drive("click:4")["requested"], 4)
        self.wait_for(lambda: self.drive()["fallbacks"])
        self.assertEqual(self.drive()["fallbacks"], ["workspace 4"])

        hold.touch()
        try:
            self.assertEqual(self.drive("click:2")["requested"], 2)
            self.wait_for(lambda: not self.drive()["requested"])
        finally:
            hold.unlink()
        self.wait_for(lambda: self.drive()["fallbacks"] == ["workspace 4", "workspace 2"])

    def test_switching_and_trackpad(self):
        self.assertEqual(self.drive("click:3")["requested"], 3)
        moving = self.drive("current:3")
        self.assertLess(moving["selectedX"], moving["center"])
        self.wait_for(lambda: self.drive()["selectedX"] == moving["center"])
        for _ in range(5):
            self.assertEqual(self.drive("wheel:-20")["requested"], 0)
        self.assertEqual(self.drive("wheel:-20")["requested"], 4)
        self.drive("current:4")
        self.assertEqual(self.drive("touch:15")["requested"], 0)
        self.assertEqual(self.drive("touch:15")["requested"], 3)
        self.wait_for(lambda: 'workspace = "3"' in (self.home / "dispatch").read_text())
        self.drive("current:3")
        self.configure("scroll: false")
        self.assertEqual(self.drive("wheel:120")["requested"], 0)
        external = self.drive("current:1")
        self.assertEqual(external["selectedX"], external["center"])
        self.configure("trackpad_speed: 1")
        self.assertEqual(self.drive("touch:-30")["requested"], 0)
        self.assertEqual(self.drive("touch:-30")["requested"], 2)
        self.assertEqual(self.drive("wheel:-120")["requested"], 3)
        self.assertEqual(self.drive("wheel:120")["requested"], 2)

    def test_occupied_mode_recovers_after_a_monitor_change(self):
        self.configure("visibility: occupied")
        self.drive("current:0")
        self.drive("occupied:[]")
        self.wait_for(lambda: not self.drive()["labels"])
        self.drive("current:2")
        self.drive("occupied:[1,3]")
        self.wait_for(lambda: self.drive()["labels"] == ["1", "2", "3"])
        self.drive("occupied:[1]")
        self.drive("occupied:[1,3]")
        time.sleep(.25)
        self.assertEqual(self.drive()["labels"], ["1", "2", "3"])

    def test_workspace_hover_covers_the_gap_between_numbers(self):
        self.assertEqual(self.drive("gap:2"), [2, 2, 3])
        self.configure("gap: 6, indicator: custom, labels: {2: Code, 3: Web}")
        self.assertEqual(self.drive("gap:2"), [2, 2, 2, 3, 3, 3])

    def test_hover_and_window_focus(self):
        self.assertFalse(self.drive("hover:1")["preview"])
        self.wait_for(lambda: self.drive()["preview"] == 1)
        self.assertEqual(self.drive("hover:3")["preview"], 3)
        self.drive("enter")
        time.sleep(.25)
        self.assertEqual(self.drive()["preview"], 3)
        self.assertEqual(self.drive("focus")["focused"], "Firefox3")
        self.assertFalse(self.drive()["preview"])
        self.drive("hover:3")
        self.drive("current:3")
        time.sleep(.42)
        self.assertFalse(self.drive()["preview"])
        self.configure("preview: none")
        self.drive("hover:5")
        time.sleep(.42)
        self.assertFalse(self.drive()["preview"])
