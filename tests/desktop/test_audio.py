"""Check the bar and panel against the same simulated PipeWire output."""

import json
import shutil
import subprocess

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class AudioTest(SwayTest):
    def mock_audio(self):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        device = shell / "widgets/audio/AudioDevice.qml"
        device.write_text(device.read_text().replace(
            "readonly property var audio: node?.audio ?? null",
            "readonly property QtObject audio: QtObject { property real volume: 0.44; property bool muted: false }"
        ).replace("Pipewire.", "routes.").replace(
            "property PwObjectTracker tracker: PwObjectTracker { objects: root.node ? [root.node] : [] }",
            """property QtObject routes: QtObject {
                property var nodes: ({values: []})
                property var defaultAudioSink
                property var defaultAudioSource
                property var preferredDefaultAudioSink
                property var preferredDefaultAudioSource
            }"""
        ))
        return shell

    def run_channel(self, actions):
        shell = self.mock_audio()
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
        FocusSurface {
            AudioChannel { id: row; y: 50; width: 300; channel: bar.provider.playback }
        }
        function icon(control) {
            const face = control.children.find(i => i instanceof PressFace)
            return face.children.find(i => i instanceof SwapGlyph)
        }
        Timer {
            interval: 150; running: true
            onTriggered: {
""" + actions + """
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
        return readings, output

    def test_route_waits_for_confirmation_removal_or_timeout(self):
        readings, output = self.run_channel("""
                const channel = row.channel
                const routes = channel.routes
                const label = row.children.find(item => item instanceof SelectionLabel)
                const selector = row.children.find(item => item instanceof AudioSelector)
                const speakers = {description: "Speakers", isSink: true, audio: {}}
                const fallback = {description: "Fallback", isSink: true, audio: {}}
                const headset = {description: "Headset", isSink: true, audio: {}}
                function report() {
                    console.log("RESULT", JSON.stringify([selector.pending, selector.displayText,
                        label.text, row.canAdjust, selector.enabled]))
                }
                routes.nodes = {values: [speakers, fallback, headset]}
                routes.defaultAudioSink = speakers
                channel.select(headset)
                report()
                routes.defaultAudioSink = fallback
                report()
                routes.defaultAudioSink = routes.preferredDefaultAudioSink
                report()
                channel.select(speakers)
                routes.nodes = {values: [fallback, headset]}
                report()
                channel.select(fallback)
                report()
                channel.routeTimeout.triggered()
                report()
                row.width = 198
                for (const device of [channel, bar.provider.capture]) {
                    row.channel = device
                    device.audio.muted = true
                    device.routeRejected = true
                    label.forceLayout()
                    console.log("RESULT", JSON.stringify([label.text, label.truncated, selector.Accessible.description]))
                }
                Qt.quit()
""")
        self.assertNotIn("TypeError", output)
        waiting = [True, "Headset", "Output", False, False]
        failed = [False, "Headset", "Output · Change failed", True, True]
        self.assertEqual(readings, [waiting, waiting, [False, "Headset", "Output", True, True],
                                    failed, [True, "Fallback", "Output", False, False], failed,
                                    ["Output · Failed", False, "Output · Change failed"],
                                    ["Input · Failed", False, "Input · Change failed"]], output)

    def test_bar_highlight_stays_between_hover_and_open(self):
        readings, output = self.run_channel("""
                bar.spec = Object.assign({}, bar.spec, {states: {
                    hover: {background: "#242424"}, open: {background: "#38aaaaaa"}
                }})
                const face = bar.children.find(i => i instanceof PressFace)
                const pill = face.children.find(i => i instanceof Surface)
                keys.mouseMove(bar, 15, 15)
                keys.wait(220)
                function sample() {
                    const fill = Qt.tint("#101010", pill.color)
                    console.log("RESULT", Math.round(fill.r * 255))
                }
                sample()
                pill.colorChanged.connect(sample)
                bar.popupOpen = true
                keys.wait(220)
                bar.popupOpen = false
                keys.wait(220)
                Qt.quit()
""")
        self.assertTrue(readings, output)
        self.assertEqual((readings[0], readings[-1]), (36, 36), readings)
        self.assertAlmostEqual(max(readings), 50, delta=1, msg=readings)
        self.assertGreaterEqual(min(readings), 35, readings)

    def test_wheel_distance_is_independent_of_event_size(self):
        readings, output = self.run_channel("""
                const track = row.children.find(i => i instanceof SliderInput)
                const audio = row.channel.audio
                for (const count of [1, 6, 10, 12]) {
                    for (const total of [120, -120]) {
                        for (const control of [bar.provider, track]) {
                            audio.volume = 0.44
                            for (let i = 0; i < count; ++i) control.scroll(total / count)
                            console.log("RESULT", row.channel.level)
                        }
                    }
                }
                bar.provider.scroll(80)
                track.scroll(12)
                console.log("RESULT", Math.round(audio.volume * 1000))
                audio.volume = 0.986
                audio.muted = true
                bar.provider.scroll(-80)
                console.log("RESULT", JSON.stringify([audio.volume, audio.muted]))
                track.scroll(120)
                console.log("RESULT", JSON.stringify([audio.volume, audio.muted]))
                const mic = bar.provider.capture
                mic.audio.muted = true
                mic.adjust(-10)
                console.log("RESULT", JSON.stringify([mic.audio.volume, mic.audio.muted]))
                Qt.quit()
""")
        self.assertEqual(readings, [49, 49, 39, 39] * 4 + [395, [0.986, True], [1, False], [0, True]], output)

    def test_panel_keeps_feedback_local_and_bar_reports_to_island(self):
        readings, output = self.run_channel("""
                const events = []
                bar.provider.feedback.connect((level, muted) => events.push([level, muted]))
                const track = row.children.find(i => i.Accessible.role === Accessible.Slider)
                keys.mouseClick(track, 150, 16)
                keys.mouseClick(row.children.find(i => i instanceof PanelButton))
                console.log("RESULT", JSON.stringify([row.channel.level, row.channel.muted, events.length]))
                bar.provider.scroll(120)
                bar.click("right", true)
                console.log("RESULT", JSON.stringify(events))
                Qt.quit()
""")
        self.assertEqual(readings, [[50, True, 0], [[55, False], [55, True]]], output)

    def test_output_shortcuts_adjust_once_and_show_feedback(self):
        shell = self.mock_audio()
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [media], feedback: [audio]}
  - widgets: [audio, media]
""")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        host = self.start("qs", "-n", "-p", shell)

        def ipc(method):
            return subprocess.run(["qs", "ipc", "--pid", str(host.pid), "call", "pleat", method],
                                  env=self.env, capture_output=True, text=True, timeout=3)

        self.wait_for(lambda: ipc("status").returncode == 0)
        for method, level, muted in (("volumeUp", 49, False), ("toggleMute", 49, True), ("volumeDown", 44, False)):
            ipc(method).check_returncode()
            state = json.loads(ipc("status").stdout)
            self.assertEqual((state["output"], state["muted"], state["popup"]), (level, muted, None))
        self.wait_for(lambda: json.loads(ipc("status").stdout)["layout"]["islands"][1]["width"] == 240)

    def test_keyboard_mute_interrupts_pointer_feedback_without_moving_the_level(self):
        readings, output = self.run_channel("""
                const button = row.children.find(i => i instanceof PanelButton)
                const level = row.children.find(i => i.text === "44%")
                const icons = [win.icon(bar), win.icon(button)]
                const baseline = level.y
                keys.mouseClick(button)
                Qt.callLater(() => {
                    console.log("RESULT", JSON.stringify([row.channel.muted, level.y === baseline,
                        Qt.colorEqual(bar.paint.color, Style.palette.yellow), ...icons.map(i => i.current.opacity < 1)]))
                    button.forceActiveFocus()
                    keys.keyClick(Qt.Key_Space)
                    Qt.callLater(() => {
                        console.log("RESULT", JSON.stringify([row.channel.muted, level.y === baseline,
                            ...icons.map(i => i.current.opacity)]))
                        Qt.quit()
                    })
                })
""")
        self.assertEqual(readings, [[True, True, True, True, True], [False, True, 1, 1]], output)

    def test_volume_ring_follows_keyboard_after_pointer_adjustments(self):
        readings, output = self.run_channel("""
                const track = row.children.find(i => i.Accessible.role === Accessible.Slider)
                const ring = track.children.find(i => i instanceof FocusRing)
                const report = () => console.log("RESULT", JSON.stringify([row.channel.level, ring.visible]))
                for (const x of [221, 79]) {
                    keys.mouseMove(track, x, 16)
                    console.log("RESULT", JSON.stringify([row.channel.level, track.filled, track.target]))
                }
                keys.mouseDrag(track, 79, 16, 71, 0, Qt.LeftButton)
                keys.mouseMove(track, 150, -10)
                report()
                keys.keyClick(Qt.Key_Right)
                report()
                keys.mouseWheel(track, 150, 16, 0, 120, Qt.NoButton)
                report()
                keys.keyClick(Qt.Key_Tab)
                keys.keyClick(Qt.Key_Backtab)
                report()
                keys.mouseClick(track, 221, 16)
                report()
                Qt.quit()
""")
        self.assertEqual(readings, [[44, 18, 30], [44, 18, 10], [50, False], [51, True], [56, False], [56, True], [75, False]], output)
