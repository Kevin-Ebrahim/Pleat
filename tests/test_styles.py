import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from pleat_cli import DEFAULTS, snapshot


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
        shell = shutil.copytree(DEFAULTS.parent / "native", self.root / "native")
        (shell / "shell.qml").write_text("""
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
        env = dict(HOME=str(self.root), XDG_RUNTIME_DIR=str(self.root), QT_QPA_PLATFORM="offscreen",
                   PATH=os.environ["PATH"], LANG="C.UTF-8", PLEAT_SNAPSHOT=json.dumps(snapshot(self.file)))
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        before, after = [json.loads(line.split("POSITIONS ")[1])
                         for line in output.splitlines() if "POSITIONS " in line]
        self.assertEqual(len(before), 5)
        self.assertEqual(before, after)
