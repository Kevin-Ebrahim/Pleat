"""Run the real battery provider against synthetic readings and a private profile command."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot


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

    def test_narrow_panel_keeps_battery_health_and_rate(self):
        readings, _ = self.run_provider("""
    Loader {
        id: panel
        width: 280 - 42
        sourceComponent: device.panel
    }
    function labels(item) {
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
            Qt.quit()
        })
    }
""")
        self.assertIn("Health 87%", readings[0])
        self.assertIn("10.0 W", " ".join(readings[0]))

    def test_focus_scrolls_profile_rows_into_view_in_both_directions(self):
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
        self.assertEqual([p[0] for p in positions], ["Power saver", "Balanced", "Power saver"])
        for name, top, bottom in positions:
            self.assertGreaterEqual(top, 59, name)
            self.assertLessEqual(bottom, 120 - 13, name)

    def test_busy_choice_ignores_activation_until_ready(self):
        readings, _ = self.run_provider("""
    Window {
        visible: true
        width: 320; height: 200
        ChoiceList {
            id: choices
            width: parent.width
            options: [{label: "Power saver", value: "power-saver"}]
            current: "balanced"
            busy: true
            onChosen: value => console.log("RESULT", JSON.stringify(value))
        }
        Component.onCompleted: Qt.callLater(() => {
            const row = choices.nextItemInFocusChain(true)
            row.choose()
            choices.busy = false
            row.choose()
            Qt.quit()
        })
    }
""")
        self.assertEqual(readings, ["power-saver"])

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
