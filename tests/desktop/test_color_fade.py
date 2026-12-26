"""Check the colours visible behind both ends of a fading gradient."""

import json
import shutil
import subprocess

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import OffscreenTest


class ColorFadeTest(OffscreenTest):
    def test_gradient_reversal_on_light_and_dark_surfaces(self):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell

ShellRoot {
    Window {
        visible: true
        width: 100; height: 100
        TestCase { id: keys; when: false }
        Surface {
            id: panel
            anchors.fill: parent
            property bool open: false
            skin: ({background: open ? ["#38aabbcc", "#fff0e0"] : ["#242424", "transparent"]})
            ColorFade { id: topFade; target: panel.topFill; motionEnabled: true }
            ColorFade { id: bottomFade; target: panel.bottomFill; motionEnabled: true }
            color: topFade.value
            bottomColor: bottomFade.value
            function sample() {
                const channels = []
                for (const paper of ["#101010", "#f8f8f8"]) {
                    for (const stop of [color, bottomColor]) {
                        const c = Qt.tint(paper, stop)
                        channels.push(c.r, c.g, c.b)
                    }
                }
                console.log("SAMPLE", JSON.stringify(channels.map(v => Math.round(255 * v))))
            }
        }
        Timer {
            interval: 100; running: true
            onTriggered: {
                panel.sample()
                panel.colorChanged.connect(() => panel.sample())
                panel.bottomColorChanged.connect(() => panel.sample())
                panel.open = true
                keys.wait(250)
                panel.sample()
                console.log("REVERSE")
                panel.open = false
                keys.wait(60)
                panel.open = true
                keys.wait(250)
                panel.sample()
                Qt.quit()
            }
        }
    }
}
""")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(DEFAULTS / "pleat.yaml"))
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env, capture_output=True, text=True, timeout=5)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        opening, reverse = output.split("REVERSE")
        frames = [[json.loads(line.split("SAMPLE ")[1]) for line in part.splitlines() if "SAMPLE " in line]
                  for part in (opening, reverse)]
        start, end = frames[0][0], frames[0][-1]
        self.assertEqual(start[:6], [36, 36, 36, 16, 16, 16])
        self.assertEqual(end[3:6], [255, 240, 224])
        self.assertEqual(frames[1][-1], end)
        for samples in frames:
            for a, b, channel in zip(start, end, zip(*samples)):
                self.assertGreaterEqual(min(channel), min(a, b) - 1, channel)
                self.assertLessEqual(max(channel), max(a, b) + 1, channel)
            self.assertTrue(any(start[3] < frame[3] < end[3] for frame in samples), samples)
