"""Run the real battery provider against synthetic readings and a private profile command."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class BatteryFeedbackTest(SwayTest):
    def test_warnings_and_once_per_discharge_notifications(self):
        # UPower can send a real low-battery alert before the first simulated reading.
        self.env["DBUS_SYSTEM_BUS_ADDRESS"] = f"unix:path={self.home}/no-system-bus"
        notify = self.home / "notify-send"
        notify.write_text('#!/bin/sh\necho "$*" >> "$HOME/notices"\n')
        notify.chmod(0o755)
        layout = self.home / "pleat.yaml"
        layout.write_text("theme: {source: custom}\nislands: [{widgets: [battery]}]")
        self.env.update(PATH=f"{self.home}:{self.env['PATH']}", PLEAT_SNAPSHOT=json.dumps(snapshot(layout, self.env)))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        (shell / "shell.qml").write_text("""
import QtQuick
import Quickshell
import Quickshell.Services.UPower

ShellRoot {
    Window {
        visible: true
        width: 360; height: 400
        StatusWidget {
            id: pill
            spec: Style.config.widgets[0]
            page: null
            popupOpen: false
        }
        BatteryState { spec: pill.spec; battery: pill.provider.battery }
        Loader { id: popup; y: 50; width: 280; sourceComponent: pill.provider.panel }
        Timer {
            interval: 60; running: true; repeat: true
            property int step: 0
            property var readings: [
                21, 20, 16, 11, 10, 9, 11, 10, 5, 6, 5,
                [5, UPowerDeviceState.Charging], 4, [6, UPowerDeviceState.Charging],
                // Recharging during suspend can skip the Charging state.
                10, 5, [100, UPowerDeviceState.FullyCharged], 99, 11, 10, 5
            ]
            onTriggered: {
                if (step) console.log("RESULT", JSON.stringify([pill.paint.color.toString(), pill.paint.labelColor.toString(),
                    pill.provider.iconChoices[0], popup.item.status, popup.item.accent.toString(), pill.width]))
                if (step === readings.length) { Qt.quit(); return }
                const sample = readings[step++]
                const [level, state] = Array.isArray(sample) ? sample : [sample, UPowerDeviceState.Discharging]
                pill.provider.battery = {isLaptopBattery: true, isPresent: true,
                    percentage: level / 100, timeToEmpty: level > 5 ? 720 : 0, state}
            }
        }
    }
}
""")
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Unable to assign")
        rows = [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]
        self.assertEqual(len({row[5] for row in rows}), 1)
        self.assertEqual(rows[0][3], "On battery")
        for i in (1, 2, 3, 6):
            self.assertEqual(rows[i][:2], ["#ffcd75"] * 2)
            self.assertEqual(rows[i][3:5], ["Low battery", "#ffcd75"])
        for i in (4, 5, 7, 8, 9, 10, 12):
            self.assertEqual(rows[i][:5], ["#ef7777", "#ef7777", "󰂃", "Critical", "#ef7777"])
        self.assertEqual(rows[11][:2], ["#89a4ff", rows[0][1]])
        self.assertEqual(rows[16][:2], rows[0][:2])
        self.assertEqual(rows[11][2:4], ["󰂄", "Charging"])
        self.assertEqual(rows[16][3], "Fully charged")
        alerts = [
            "--app-name=Pleat Low battery (10%) 12 min left",
            "--app-name=Pleat Critical battery (5%) Plug in your charger.",
        ]
        self.assertEqual((self.home / "notices").read_text().splitlines(),
                         alerts + ["--app-name=Pleat Critical battery (4%) Plug in your charger."] + alerts * 2)


@unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
class BatteryTest(unittest.TestCase):
    def run_provider(self, body, unavailable=False, fail_save_once=False):
        home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        if unavailable:
            (home / "down").touch()
        if fail_save_once:
            (home / "fail-save").touch()
        shell = shutil.copytree(ROOT / "ui", home / "ui")
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell
import Quickshell.Services.UPower

ShellRoot {
    BatteryState {
        id: device
        spec: ({id: "battery", profile_command: ["fake-set"]})
        unplugged: false
        battery: ({isLaptopBattery: true, isPresent: true})
        packs: [{healthSupported: true, healthPercentage: 87.4}]
    }
    function report() { console.log("RESULT", JSON.stringify(device.data)) }
""" + body + "\n}")
        for name, script in {
            "busctl": """
echo "$*" >> "$HOME/history-calls"
case "$*" in
    *battery_BAT2*GetHistory*) sleep 0.3; exit 1 ;;
    *battery_BAT1*GetHistory*) sleep 0.3; echo '{"data":[[]]}' ;;
    *GetHistory*)
        now=$(date +%s)
        printf '{"data":[[[%s,80,4],[%s,79.6,1],[%s,74.2,1],[%s,68,2],[%s,59,2],[%s,0,0],[%s,101,1]]]}\\n' \
            "$((now-60))" "$((now-300))" "$((now-600))" "$((now-28800))" "$((now-90000))" "$((now-150))" "$((now-180))" ;;
    *ChargeCycles*) echo '{"data":418}' ;;
esac
""",
            "powerprofilesctl": """
[ -f "$HOME/down" ] && exit 1
if [ -f "$HOME/saved" ]; then
    printf '  balanced:\\n* power-saver:\\n'
else
    printf '* balanced:\\n  power-saver:\\n'
fi
""",
            "fake-set": """
echo "$1" >> "$HOME/calls"
[ "$1" = power-saver ] || exit 1
echo saved > "$HOME/saved"
if [ -f "$HOME/fail-save" ]; then
    mv "$HOME/fail-save" "$HOME/failed"
    exit 1
fi
"""
        }.items():
            command = home / name
            command.write_text("#!/bin/sh\n" + script)
            command.chmod(0o755)
        env = dict(HOME=str(home), XDG_RUNTIME_DIR=str(home), QT_QPA_PLATFORM="offscreen",
                   PLEAT_SNAPSHOT=json.dumps(snapshot(DEFAULTS / "pleat.yaml")),
                   PATH=f"{home}:{os.environ['PATH']}", LANG="C.UTF-8")
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot set activeFocusOnTab")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line], home

    def test_reported_times_rate_fallback_and_stale_estimates(self):
        readings, _ = self.run_provider("""
    Component.onCompleted: {
        const sample = {isLaptopBattery: true, isPresent: true, percentage: 0.6,
                        energy: 30, energyCapacity: 50, changeRate: 10}
        for (const values of [
            {state: UPowerDeviceState.Charging, timeToFull: 3600, timeToEmpty: 100},
            {state: UPowerDeviceState.Charging, timeToFull: 0},
            {state: UPowerDeviceState.Discharging, timeToEmpty: 5400, timeToFull: 300},
            {state: UPowerDeviceState.Discharging, changeRate: -15},
            {state: UPowerDeviceState.Discharging, changeRate: 0},
            {state: UPowerDeviceState.FullyCharged, timeToEmpty: 13820400},
            {state: UPowerDeviceState.PendingCharge, timeToFull: 3600}
        ]) {
            device.battery = Object.assign({}, sample, values)
            report()
        }
        Qt.callLater(Qt.quit)
    }
""")
        self.assertEqual([r["seconds"] for r in readings], [3600, 7200, 5400, 7200, 0, 0, 0])
        self.assertEqual(readings[0]["health"], 87)
        self.assertEqual(readings[0]["percent"], 60)

    def test_charge_digits_do_not_move_the_neighbouring_icons(self):
        positions, _ = self.run_provider("""
    Window {
        visible: true
        width: 1200; height: 600
        PopupHost { id: popup; origin: 600; maxHeight: 500; edge: 14; barScale: 1 }
        BarLayout { id: bar; host: popup; monitor: null }
        Timer {
            interval: 80; running: true
            onTriggered: {
                const battery = bar.findWidget("battery").provider
                for (const percentage of [0.09, 0.99, 1]) {
                    battery.battery = {isLaptopBattery: true, isPresent: true, percentage}
                    console.log("RESULT", JSON.stringify(bar.findWidget("network").x))
                }
                Qt.quit()
            }
        }
    }
""")
        self.assertEqual(len(positions), 3)
        self.assertGreater(positions[0], 0)
        self.assertEqual(len(set(positions)), 1)

    def test_narrow_panel_discloses_details_on_demand(self):
        readings, home = self.run_provider("""
    Loader {
        id: panel
        width: 280 - 42
        sourceComponent: device.panel
    }
    function labels(item) {
        if (item instanceof BatteryGraph && !item.visible) return []
        let result = item.text ? [item.text] : []
        for (const child of item.children) result = result.concat(labels(child))
        return result
    }
    Component.onCompleted: {
        device.battery = {isLaptopBattery: true, isPresent: true, percentage: 0.6,
                          energy: 30, energyCapacity: 50, changeRate: 10,
                          state: UPowerDeviceState.Discharging}
        Qt.callLater(() => {
            console.log("RESULT", JSON.stringify(labels(panel)))
            const disclosure = panel.item.children.find(c => c.Accessible.name === "Battery details")
            disclosure.activated(false)
            Qt.callLater(() => {
                console.log("RESULT", JSON.stringify(labels(panel)))
                console.log("RESULT", JSON.stringify([panel.item.handleEscape(), panel.item.handleEscape()]))
                console.log("RESULT", JSON.stringify(labels(panel)))
                Qt.quit()
            })
        })
    }
""")
        compact, expanded, handled, closed = readings
        self.assertEqual(handled, [True, False])
        for labels in [compact, closed]:
            self.assertIn("Show details", labels)
            self.assertIn("10.0 W out", labels)
            self.assertNotIn("Battery health", labels)

        self.assertNotIn("Battery level", expanded)
        for label in ["Hide details", "Battery health", "87%", "30.0 / 50.0 Wh", "10.0 W out"]:
            self.assertIn(label, expanded)
        self.assertFalse((home / "history-calls").exists())

    def test_history_ranges_share_one_request_for_the_physical_pack(self):
        readings, home = self.run_provider("""
    Window {
        visible: true
        width: 320; height: 300
        BatteryDetails {
            id: details
            width: parent.width
            tones: Style
            info: device.data
            accent: Style.accent
            device: "BAT0"
        }
        Timer {
            interval: 25; running: true; repeat: true
            onTriggered: {
                if (details.cycles !== 418 || !details.samples.length) return
                for (const graph of details.children) {
                    if (!(graph instanceof BatteryGraph)) continue
                    console.log("RESULT", JSON.stringify([graph.visible, graph.hours, graph.points.map(p => p[1])]))
                    for (const hours of [6, 24, 168]) {
                        // A keyboard selection must settle even during a pointer transition.
                        graph.selectRange(hours, true)
                        graph.selectRange(hours)
                        console.log("RESULT", JSON.stringify([graph.blend, graph.points.map(p => p[1])]))
                    }
                }
                Qt.quit()
            }
        }
    }
""")
        recent = [74.2, 79.6, 80]
        day = [68, *recent]
        self.assertEqual(readings, [[True, 24, day], [1, recent], [1, day], [1, [59, *day]]])
        calls = (home / "history-calls").read_text()
        self.assertEqual(calls.count("GetHistory suu charge 604800 10080"), 1)
        self.assertEqual(calls.count("ChargeCycles"), 1)
        self.assertEqual(calls.count("/devices/battery_BAT0"), 2)

    def test_failed_history_keeps_metrics_still_and_ranges_out_of_tab_order(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 320; height: 260
        BatteryDetails {
            id: details
            width: parent.width
            device: "BAT2"
            info: ({percent: 70, capacity: 50, energy: 35, health: null})
            tones: Style
            accent: Style.accent
        }
        Timer {
            property bool sampled: false
            property bool settled: false
            interval: 30; running: true; repeat: true
            onTriggered: {
                if (sampled && details.historyPending) return
                if (sampled && !settled) {
                    settled = true
                    return
                }
                const energy = details.children.find(item => item.label === "Energy")
                const graph = details.children.find(item => item instanceof BatteryGraph)
                const selector = graph.children.find(c => c instanceof SegmentedControl)
                const ranges = selector.children
                    .filter(c => c.Accessible.role === Accessible.RadioButton)
                console.log("RESULT", JSON.stringify([energy.y, graph.visible,
                    ranges.filter(c => c.activeFocusOnTab).length,
                    ranges.map(c => selector.opacity * c.opacity)]))
                if (sampled) Qt.quit()
                sampled = true
            }
        }
    }
""")
        pending, failed = readings
        self.assertGreater(pending[0], 0)
        self.assertEqual(failed, pending)
        self.assertEqual(pending[1:3], [True, 0])
        self.assertEqual(len(pending[3]), 3)
        for opacity in pending[3]:
            self.assertAlmostEqual(opacity, 0.45)

    def test_empty_history_keeps_ranges_and_defaults_to_week_if_only_older_readings_exist(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 198; height: 240
        BatteryDetails {
            id: details
            width: parent.width
            device: "BAT1"
            info: ({percent: 70, capacity: 50, energy: 35, health: null})
            tones: Style
            accent: Style.accent
        }
        Timer {
            property real initialY: -1
            interval: 25; running: true; repeat: true
            onTriggered: {
                const energy = details.children.find(item => item.label === "Energy")
                if (!details.historyAvailable) {
                    if (initialY < 0) initialY = energy.y
                    return
                }
                console.log("RESULT", JSON.stringify([initialY, energy.y]))
                const graph = details.children.find(item => item instanceof BatteryGraph)
                const report = () => console.log("RESULT", JSON.stringify([graph.visible, graph.hours, graph.points.length]))
                report()
                details.samples = [[details.now - 180000, 90, 1], [details.now - 179700, 92, 1]]
                report()
                graph.selectRange(24)
                details.now += 60
                report()
                Qt.quit()
            }
        }
    }
""")
        before, after = readings[0]
        self.assertGreater(before, 0)
        self.assertEqual(before, after)
        self.assertEqual(readings[1:], [[True, 24, 0], [True, 168, 2], [True, 24, 0]])

    def test_scrubbing_chooses_the_earlier_reading_on_ties_and_across_sleep(self):
        readings, _ = self.run_provider("""
    BatteryGraph {
        id: graph
        width: 282
        tones: Style
        accent: Style.accent
        percent: 80
        now: 86400
        samples: [[10800, 90, 2], [21600, 80, 2], [21600, 79, 2], [64800, 52, 2], [75600, 45, 2]]
    }
    Component.onCompleted: Qt.callLater(() => {
        const plot = graph.children.find(item => item.Accessible.role === Accessible.Slider)
        const indices = [0, 48, 49, 64, 65, 128, 129, 256].map(x => {
            plot.inspect(x)
            return graph.cursor
        })
        console.log("RESULT", JSON.stringify(indices))
        const expected = [Style.palette.battery_critical, Style.palette.battery_low, Style.accent]
        console.log("RESULT", JSON.stringify([10, 20, 21].map((v, i) => Qt.colorEqual(graph.trace.colorAt(v), expected[i]))))
        Qt.quit()
    })
""")
        self.assertEqual(readings, [[0, 0, 1, 1, 2, 2, 3, 4], [True, True, True]])

    def test_level_history_scrubs_charging_samples_and_keeps_sparse_ranges_visible(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 198; height: 240
        TestCase { id: keys; when: false }
        BatteryGraph {
            id: graph
            width: parent.width
            tones: Style
            accent: Style.accent
            percent: 80
            now: 100000
            samples: [[20000, 30, 2], [80000, 51.6, 1], [80300, 55, 1], [99990, 80, 4]]
        }
        Component.onCompleted: Qt.callLater(() => {
            const plot = graph.children.find(item => item.Accessible.role === Accessible.Slider)
            const report = () => console.log("RESULT", JSON.stringify(
                [graph.visible, graph.hours, plot.enabled, plot.Accessible.description]))
            report()
            const ranges = graph.children.find(c => c instanceof SegmentedControl)
            const options = ranges.children.filter(c => c instanceof PanelButton)
            const navigation = []
            function record() {
                const stops = options.filter(c => c.activeFocusOnTab)
                navigation.push([stops.length, graph.hours, graph.Window.activeFocusItem.Accessible.name])
            }
            options.find(c => c.activeFocusOnTab).forceActiveFocus()
            record()
            keys.mouseClick(options[2])
            record()
            keys.keyClick(Qt.Key_Right)
            record()
            options[1].Accessible.pressAction()
            record()
            keys.keyClick(Qt.Key_Left)
            record()
            keys.keyClick(Qt.Key_Tab)
            const leftGroup = plot.activeFocus
            graph.selectRange(24)
            graph.selectRange(6)
            console.log("RESULT", JSON.stringify([navigation, leftGroup, plot.activeFocus]))
            plot.inspect(0)
            report()
            plot.step(1)
            report()
            graph.samples = [[20000, 80, 4], [99990, 80, 4]]
            graph.selectRange(6)
            report()
            graph.samples = [[99990, 80, 4]]
            report()
            graph.samples = []
            report()
            graph.selectRange(168)
            report()
            Qt.quit()
        })
    }
""")
        current, navigation, first, charging, sparse, single, empty, week = readings
        self.assertEqual(navigation, [[[1, 24, "Last 24 hours"], [1, 168, "Last seven days"],
                                       [1, 6, "Last 6 hours"], [1, 24, "Last 24 hours"],
                                       [1, 6, "Last 6 hours"]], True, True])
        self.assertEqual(current, [True, 24, True, "80% Now"])
        self.assertEqual(first[:3], [True, 6, True])
        self.assertRegex(first[3], r"^52% \d\d:\d\d · Charging$")
        self.assertRegex(charging[3], r"^55% \d\d:\d\d · Charging$")
        for reading in [sparse, single, empty]:
            self.assertEqual(reading, [True, 6, False, "80% Now"])
        self.assertEqual(week, [True, 168, False, "80% Now"])

    def test_focus_scrolls_profile_and_disclosure_into_view_in_both_directions(self):
        positions, _ = self.run_provider("""
    Window {
        width: 320; height: 200
        visible: true
        PopupHost { id: popup; origin: 160; maxHeight: 200; edge: 14; barScale: 1 }
        PopupPage {
            id: page
            host: popup
            widget: device
            selected: true
            width: 278; height: 120
        }
        Timer {
            interval: 50
            running: true
            repeat: true
            onTriggered: {
                if (device.power.busy) return
                const first = page.nextItemInFocusChain(true)
                const second = first.nextItemInFocusChain(true)
                for (const row of [first, second, first]) {
                    row.forceActiveFocus()
                    const top = row.mapToItem(page, 0, 0).y
                    console.log("RESULT", JSON.stringify([row.Accessible.name, top, top + row.height]))
                }
                Qt.quit()
            }
        }
    }
""")
        self.assertEqual([p[0] for p in positions], ["Power profile", "Battery details", "Power profile"])
        for name, top, bottom in positions:
            self.assertGreaterEqual(top, 59, name)
            self.assertLessEqual(bottom, 120 - 13, name)

    def test_busy_choice_ignores_activation_until_ready(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 320; height: 200
        TestCase { id: keys; when: false }
        ChoiceList {
            id: choices
            width: 280
            options: [{label: "Power saver", value: "power-saver"},
                      {label: "Balanced for long work sessions away from a charger", value: "balanced"}]
            current: "balanced"
            busy: true
            onChosen: value => console.log("RESULT", JSON.stringify(value))
        }
        Component.onCompleted: Qt.callLater(() => {
            const row = choices.nextItemInFocusChain(true)
            const face = row.children.find(item => item instanceof PressFace)
            row.choose()
            keys.mousePress(row, 40, 17)
            console.log("RESULT", JSON.stringify(face.down))
            keys.mouseRelease(row, 40, 17)
            choices.busy = false
            keys.mousePress(row, 40, 17)
            console.log("RESULT", JSON.stringify([face.down, row.scale]))
            keys.mouseRelease(row, 40, 17)
            choices.focusCurrent()
            const selected = row.nextItemInFocusChain(true)
            const hint = selected.children.find(item => item instanceof PanelHint)
            console.log("RESULT", JSON.stringify([selected.activeFocus, hint.active, row.pointed]))
            Qt.quit()
        })
    }
""")
        self.assertEqual(readings, [False, [True, 1], "power-saver", [True, True, False]])

    def test_missing_service_leaves_profiles_unavailable(self):
        readings, home = self.run_provider("""
    Timer {
        running: true
        repeat: true
        interval: 25
        onTriggered: {
            if (device.power.busy) return
            device.power.choose("balanced")
            report()
            Qt.quit()
        }
    }
""", unavailable=True)
        self.assertIsNone(readings[0]["profile"])
        self.assertFalse(readings[0]["profiles"])
        self.assertEqual(readings[0]["profileMessage"], "Unavailable")
        self.assertFalse((home / "calls").exists())

    def test_profile_confirmation_failure_and_unsupported_choice(self):
        readings, home = self.run_provider("""
    Timer {
        property int step: 0
        interval: 25
        running: true
        repeat: true
        onTriggered: {
            const power = device.power
            if (power.busy) return
            report()
            if (step === 0) {
                power.choose("performance")
                power.choose("power-saver")
                power.choose("power-saver")
            } else if (step === 1) {
                power.choose("balanced")
            } else {
                Qt.quit()
            }
            step++
        }
    }
""")
        self.assertEqual(readings[0]["profiles"], ["power-saver", "balanced"])
        self.assertEqual([r["profile"] for r in readings], ["balanced", "power-saver", "power-saver"])
        self.assertEqual(readings[-1]["profileMessage"], "Change failed")
        self.assertEqual((home / "calls").read_text().splitlines(), ["power-saver", "balanced"])

    def test_only_profile_value_opens_the_menu(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 320; height: 220
        TestCase { id: keys; when: false }
        PowerProfileSelector { id: row; width: 280; power: device.power; tones: Style }
        Timer {
            interval: 50; running: true; repeat: true
            onTriggered: {
                if (!row.enabled) return
                const trigger = row.nextItemInFocusChain(true)
                keys.mouseClick(row, 12, 17)
                const labelOpened = trigger.popup.visible
                keys.mouseClick(row, 130, 17)
                const gapOpened = trigger.popup.visible
                keys.mouseClick(trigger)
                console.log("RESULT", JSON.stringify([labelOpened, gapOpened, trigger.popup.visible]))
                Qt.quit()
            }
        }
    }
""")
        self.assertEqual(readings, [[False, False, True]])

    def test_selector_previews_request_and_returns_to_confirmed_profile_on_failure(self):
        readings, _ = self.run_provider("""
    PowerProfileSelector { id: selector; power: device.power; tones: Style; width: 280 }
    function record() {
        console.log("RESULT", JSON.stringify([selector.profile.label, selector.pending,
                                               selector.enabled, device.power.current]))
    }
    Timer {
        property int step: 0
        interval: 25; running: true; repeat: true
        onTriggered: {
            if (device.power.busy) return
            record()
            if (step === 2) { Qt.quit(); return }
            device.power.choose(step++ === 0 ? "power-saver" : "balanced")
            record()
        }
    }
""")
        self.assertEqual(readings, [
            ["Balanced", False, True, "balanced"],
            ["Power saver", True, False, "balanced"],
            ["Power saver", False, True, "power-saver"],
            ["Balanced", True, False, "power-saver"],
            ["Power saver", False, True, "power-saver"],
        ])

    def test_retry_active_profile_after_save_failure(self):
        readings, home = self.run_provider("""
    Timer {
        property int step: 0
        interval: 25
        running: true
        repeat: true
        onTriggered: {
            if (device.power.busy) return
            report()
            if (step++ < 3) device.power.choose("power-saver")
            else Qt.quit()
        }
    }
""", fail_save_once=True)
        self.assertEqual(readings[1]["profile"], "power-saver")
        self.assertEqual([r["profileMessage"] for r in readings], ["", "Change failed", "", ""])
        self.assertEqual((home / "calls").read_text().splitlines(), ["power-saver", "power-saver"])
