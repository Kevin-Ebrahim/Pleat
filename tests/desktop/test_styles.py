import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from .pleat_cli import ROOT, snapshot


class StyleTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, XDG_STATE_HOME=str(self.root)))
        self.file = self.root / "pleat.yaml"

    @unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
    def test_workspace_positions_survive_a_change_in_font_weight(self):
        self.file.write_text("""
islands: [{widgets: [audio]}]
bar:
  workspaces: {font: Adwaita Sans, font_size: 22, letter_spacing: 3}
""")
        output = self.render("""
import QtQuick
import Quickshell

ShellRoot {
    Window {
        visible: true
        width: 500; height: 60
        Workspaces {
            id: strip
            property int activeId: 11
            monitor: ({activeWorkspace: {id: activeId}})
        }
        Timer {
            interval: 60; running: true; repeat: true
            onTriggered: {
                const chips = strip.children[0].children.filter(item => item.modelData > 0)
                console.log("POSITIONS", JSON.stringify(chips.map(item => [item.x, item.width])))
                if (strip.activeId === 11) strip.activeId = 12
                else Qt.quit()
            }
        }
    }
}
""")
        before, after = [json.loads(line.split("POSITIONS ")[1])
                         for line in output.splitlines() if "POSITIONS " in line]
        self.assertEqual(len(before), 5)
        self.assertEqual(before, after)

    @unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
    def test_widget_tints_respect_user_colours(self):
        self.file.write_text("theme: {source: custom}\nislands: []")
        output = self.render("""
import QtQuick
import Quickshell

ShellRoot {
    AiUsageState { id: usage; spec: ({id: "ai-usage"}) }
    ResourceState {
        id: ram
        spec: ({id: "ram", metrics: ["ram"], monitor: ["btop"], popup: {accent: "#00abcd"}})
    }
    Component.onCompleted: Qt.callLater(() => {
        function report(left, spec = {}) {
            usage.spec = Object.assign({id: "ai-usage"}, spec)
            AiUsageFeed.reading = {limits: left === null ? [] : [{left: 50}, {left}]}
            const paint = Style.paint(usage, false, false, false)
            console.log("RESULT", JSON.stringify([paint.color.toString(), paint.labelColor.toString()]))
        }
        for (const left of [null, 11, 10, 0]) report(left)
        console.log("RESOURCE", ram.tint.toString(), ram.colors.ram.toString())
        report(0, {color: "#abcdef"})
        report(0, {rules: [{when: {}, set: {color: "#123456"}}]})
        Qt.quit()
    })
}
""")
        rows = [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]
        self.assertIn("RESOURCE #ffcd75 #00abcd", output)
        ink = "#cabcae"
        self.assertEqual(rows, [[ink, ink], [ink, ink], ["#ffcd75", ink], ["#ef7777", ink],
                                ["#abcdef"] * 2, ["#123456"] * 2], output)

    def render(self, source):
        shell = shutil.copytree(ROOT / "ui", self.root / "ui")
        (shell / "shell.qml").write_text(source)
        env = dict(HOME=str(self.root), XDG_RUNTIME_DIR=str(self.root), QT_QPA_PLATFORM="offscreen",
                   PATH=os.environ["PATH"], LANG="C.UTF-8", PLEAT_SNAPSHOT=json.dumps(snapshot(self.file)))
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        return output

    @unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
    def test_motion_can_stop_without_waiting_for_another_update(self):
        self.file.write_text("islands: []")
        output = self.render("""
import QtQuick
import Quickshell

ShellRoot {
    Window {
        visible: true
        width: 300; height: 100
        ResourceLevel { id: level; targetValue: 0; motionEnabled: true }
        IslandReveal { id: island; showing: false }
        SegmentedControl {
            id: tabs
            width: 206
            tones: Style.panelColors({popup: {duration: island.animate ? 150 : 0}})
            labels: ["One", "Two"]
            selectedIndex: 0
            onChosen: index => selectedIndex = index
        }
        Component.onCompleted: Qt.callLater(check)
        function check() {
            const button = tabs.children.find(item => item.label === "Two")
            const indicator = tabs.children.find(item => item.width === button.width && !item.label)
            island.showing = true
            button.activated(true)
            console.log("START", JSON.stringify([level.value, island.progress, indicator.x]))
            island.animate = false
            console.log("STOP", JSON.stringify([island.progress, island.fade, indicator.x]))
            Qt.quit()
        }
    }
}
""")
        self.assertIn("START [0,0,3]", output)
        self.assertIn("STOP [1,1,103]", output)
