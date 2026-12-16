"""Check the bar and panel against the same simulated PipeWire output."""

import json
import shutil
import subprocess

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class AudioTest(SwayTest):
    def test_keyboard_mute_interrupts_pointer_feedback_without_moving_the_level(self):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        device = shell / "widgets/audio/AudioDevice.qml"
        device.write_text(device.read_text().replace(
            "readonly property var audio: node?.audio ?? null",
            "readonly property QtObject audio: QtObject { property real volume: 0.44; property bool muted: false }"
        ))
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell

ShellRoot {
    Timer { running: true; interval: 1200; onTriggered: Qt.quit() }
    Window {
        id: win
        visible: true
        width: 320; height: 160
        TestCase { id: keys; when: false }
        StatusWidget {
            id: bar
            spec: ({id: "audio", source: "audio", interactions: {right: "action"}})
            popupOpen: false; page: null
        }
        AudioChannel { id: row; y: 50; width: 300; channel: bar.provider.playback }
        function icon(control) {
            const face = control.children.find(i => i instanceof PressFace)
            return face.children.find(i => i instanceof SwapGlyph)
        }
        Timer {
            interval: 150; running: true
            onTriggered: {
                const button = row.children.find(i => i instanceof PanelButton)
                const level = row.children.find(i => i.text === "44%")
                const icons = [win.icon(bar), win.icon(button)]
                const baseline = level.y
                keys.mouseClick(button)
                Qt.callLater(() => {
                    console.log("RESULT", JSON.stringify([row.channel.muted, level.y === baseline,
                        ...icons.map(i => i.current.opacity < 1)]))
                    button.forceActiveFocus()
                    keys.keyClick(Qt.Key_Space)
                    Qt.callLater(() => {
                        console.log("RESULT", JSON.stringify([row.channel.muted, level.y === baseline,
                            ...icons.map(i => i.current.opacity)]))
                        Qt.quit()
                    })
                })
            }
        }
    }
}
""")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(DEFAULTS / "pleat.yaml"))
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env, capture_output=True, text=True, timeout=5)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        readings = [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]
        self.assertEqual(readings, [[True, True, True, True], [False, True, 1, 1]], output)
