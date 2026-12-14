"""Drive the Bluetooth panel in headless Sway with simulated BlueZ devices."""

import json
import shutil
import subprocess
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class BluetoothTest(SwayTest):
    def run_panel(self, scenario, after="", *, reject=False, rfkill=None, next_rfkill=None):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        shutil.copy(Path(__file__).with_name("bluetooth_fixture.qml"), shell / "MockService.qml")
        with (shell / "qmldir").open("a") as f:
            print("MockService 1.0 MockService.qml", file=f)
        (shell / "shell.qml").write_text("""
import QtQuick
import Quickshell
import Quickshell.Bluetooth

ShellRoot {
    MockService { id: mock }
    BluetoothState {
        id: provider
        service: mock
        spec: ({id: "bluetooth"})
    }
    Window {
        visible: true
        width: 360; height: 600
        Loader { id: page; width: 318; sourceComponent: provider.panel }
    }
    Timer { interval: 2500; running: true; onTriggered: Qt.quit() }
    function report(...values) { console.log("RESULT", JSON.stringify(values)) }
    function shows(text, item = page.item) {
        if (!item.visible) return false
        if (item.text === text) return true
        for (const child of item.children) {
            if (shows(text, child)) return true
        }
        return false
    }
    function button(label, item = page.item) {
        if (item.visible && item.enabled && item.label === label) return item
        for (const child of item.children) {
            const found = button(label, child)
            if (found) return found
        }
    }
    Component.onCompleted: {
""" + ("""
        provider.service = null
        provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
        provider.refresh()
""" if rfkill is not None else "") + """
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
""" + scenario + """
            finish.start()
        }
    }
    Timer {
        id: finish
        interval: 250
        onTriggered: {
""" + after + """
            Qt.quit()
        }
    }
}
""")
        cli = self.home / "gdbus"
        cli.write_text(f"""#!/bin/sh
if [ "$1" = wait ]; then exit 1; fi
if [ "$1" = --raw ]; then
    cat "$HOME/radios"
    if [ -f "$HOME/next" ]; then mv "$HOME/next" "$HOME/radios"; fi
    exit 0
fi
echo "$*" >> "$HOME/calls"
exit {int(reject)}
""")
        cli.chmod(0o755)
        (self.home / "omarchy-bluetooth-power").symlink_to(cli)
        (self.home / "rfkill").symlink_to(cli)
        (self.home / "radios").write_text(rfkill or "")
        if next_rfkill is not None:
            (self.home / "next").write_text(next_rfkill)
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        self.env["DBUS_SYSTEM_BUS_ADDRESS"] = f"unix:path={self.home}/no-system-bus"
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(DEFAULTS / "pleat.yaml"))
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env,
                                capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]

    def assert_property(self, path, prop, value):
        self.assertEqual((self.home / "calls").read_text(),
                         f"call --system --timeout 8 --dest org.bluez --object-path {path} "
                         f"--method org.freedesktop.DBus.Properties.Set org.bluez.{prop} <{value}>\n")

    def test_status_and_stable_device_order(self):
        results = self.run_panel("""
            report(provider.data, page.item.devices.map(d => d.name))
            mock.phone.connected = true
            mock.phone.batteryAvailable = true
            mock.radio.devices = {values: [mock.phone, ...mock.radio.devices.values]}
            report(provider.data.connectedCount, provider.data.battery, page.item.devices[4].name)
            mock.radio.enabled = false
            mock.radio.state = BluetoothAdapterState.Blocked
            report(provider.blocked, provider.canPower, provider.data.battery, page.item.devices.length)
            mock.defaultAdapter = null
            report(provider.data.available, provider.canPower)
        """)
        self.assertEqual(results, [
            [{"available": True, "powered": True, "blocked": False, "discovering": False,
              "connected": True, "connectedCount": 1, "pairedCount": 2, "battery": 84},
             ["Studio Headphones", "Mechanical Keyboard", "Desk Speaker", "Gamepad"]],
            [2, 0, "Phone"], [True, False, None, 0], [False, False],
        ])
        self.assertFalse((self.home / "calls").exists())

    def test_connection_rejection_retry_and_adapter_loss(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Connect").activated()
            provider.request(mock.headphones, "disconnect")
            report(mock.keyboard.lastAction, mock.headphones.lastAction, provider.busy)
            mock.keyboard.state = BluetoothDeviceState.Disconnected
            report(provider.error, provider.busy)
            button("Connect").activated()
            mock.keyboard.connected = true
            report(provider.data.connectedCount, provider.error, provider.busy)
            provider.request(mock.headphones, "disconnect")
            mock.headphones.connected = false
            report(mock.headphones.lastAction, provider.busy, provider.data.battery)
            provider.request(mock.pad, "pair")
            mock.defaultAdapter = null
            report(provider.busy, page.item.selected)
        """)
        self.assertEqual(results, [["connect", "", True], ["Connection failed", False],
                                   [2, "", False], ["disconnect", False, None], [False, None]])

    def test_keep_cancels_confirmation_during_navigation(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard, true)
            report(page.item.slide > 0)
            const forget = button("Forget…")
            forget.pointerActivation = true
            forget.activated()
            forget.pointerActivation = false
            report(page.item.progress, button("Keep").labelOpacity, button("Forget").labelOpacity)
            button("Keep").activated()
            report(mock.keyboard.lastAction, button("Back").labelOpacity)
            forget.activated()
            report(button("Keep").labelOpacity)
            button("Forget").activated()
            report(mock.keyboard.lastAction)
        """)
        self.assertEqual(results, [[True], [1, 0, 0], ["", 1], [1], ["forget"]])

    def test_pair_cancel_and_confirm_forget(self):
        results = self.run_panel("""
            page.item.select(mock.pad)
            button("Pair").activated()
            page.item.goBack()
            page.item.select(mock.pad)
            button("Cancel").activated()
            report(mock.pad.lastAction, provider.busy, provider.error)
            button("Pair").activated()
            mock.pad.paired = true
            mock.pad.pairing = false
            button("Forget…").activated()
            button("Keep").activated()
            report(mock.pad.lastAction, mock.pad.trusted, provider.busy)
            button("Forget…").activated()
            button("Forget").activated()
            mock.radio.devices = {values: [mock.keyboard]}
            report(mock.pad.lastAction, provider.busy, provider.error, page.item.selected)
        """)
        self.assertEqual(results, [["cancel", False, ""], ["pair", False, False],
                                   ["forget", False, "", None]])

    def test_rejected_power_change_preserves_devices(self):
        results = self.run_panel("provider.togglePower()", """
            report(provider.powered, provider.busy, provider.error, page.item.devices.length)
        """, reject=True)
        self.assert_property("/org/bluez/hci3", "Adapter1 Powered", "false")
        self.assertEqual(results, [[True, False, "Power change failed", 4]])

    def test_trust_waits_for_bluez(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Trust").activated()
        """, """
            report(provider.busy, mock.keyboard.trusted)
            mock.keyboard.trusted = true
            report(provider.busy, provider.error, button("Untrust").enabled)
        """)
        self.assert_property("/org/bluez/hci3/dev_00_00_00_00_00_02", "Device1 Trusted", "true")
        self.assertEqual(results, [[True, False], [False, "", True]])

    def test_lost_device_releases_controls_for_power_change(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Connect").activated()
            mock.radio.devices = {values: [mock.headphones]}
            report(provider.busy, provider.error, page.item.selected)
            provider.togglePower()
            mock.radio.enabled = false
        """, """
            report(provider.busy, provider.error, page.item.ready)
        """)
        self.assertEqual(results, [[False, "Device unavailable", None], [False, "", False]])
        self.assert_property("/org/bluez/hci3", "Adapter1 Powered", "false")

    def test_power_is_disabled_until_adapters_are_known(self):
        results = self.run_panel("""
            provider.service = null
            provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
            report(provider.canPower)
            provider.togglePower()
            mock.defaultAdapter = null
            provider.service = mock
            report(provider.canPower)
            provider.togglePower()
            mock.adapters = {values: [mock.radio, {dbusPath: "/org/bluez/hci1"}]}
            mock.defaultAdapter = mock.radio
            report(provider.canPower, provider.busy)
        """)
        self.assertEqual(results, [[False], [False], [True, False]])
        self.assertFalse((self.home / "calls").exists())

    def test_cold_start_recovers_only_the_blocked_bluetooth_switch(self):
        results = self.run_panel("""
            report(provider.canPower, provider.powered)
            provider.togglePower()
        """, """
            report(provider.busy)
            provider.service = mock
            report(provider.powered, provider.busy, provider.error)
        """, rfkill="0 wlan blocked unblocked\n7 bluetooth blocked unblocked\n")
        self.assertEqual(results, [[True, False], [True], [True, False, ""]])
        self.assertEqual((self.home / "calls").read_text(), "unblock 7\n")

    def test_cold_start_leaves_hardware_block_in_place(self):
        results = self.run_panel("""
            report(provider.canPower, provider.data.blocked, shows("Clear the hardware block to enable Bluetooth."))
            provider.togglePower()
        """, rfkill="4 bluetooth blocked blocked\n")
        self.assertEqual(results, [[False, True, True]])
        self.assertFalse((self.home / "calls").exists())

    def test_missing_radio_is_not_a_hardware_block(self):
        results = self.run_panel("""
            report(provider.canPower, provider.data.blocked, shows("No Bluetooth adapter found."))
        """, rfkill="1 wlan blocked blocked\n")
        self.assertEqual(results, [[False, False, True]])
        self.assertFalse((self.home / "calls").exists())

    def test_recovery_rechecks_switches_before_unblocking(self):
        results = self.run_panel("""
            report(provider.canPower)
            provider.togglePower()
        """, """
            report(provider.busy, provider.canPower, shows("Clear the hardware block to enable Bluetooth."))
        """, rfkill="7 bluetooth blocked unblocked\n",
            next_rfkill="7 bluetooth blocked blocked\n8 bluetooth blocked unblocked\n")
        self.assertEqual(results, [[True], [False, False, True]])
        self.assertFalse((self.home / "calls").exists())

    def test_recovery_never_substitutes_a_different_switch(self):
        results = self.run_panel("""
            report(provider.canPower)
            provider.togglePower()
        """, "report(provider.busy, provider.error)", rfkill="7 bluetooth blocked unblocked\n",
            next_rfkill="8 bluetooth blocked unblocked\n")
        self.assertEqual(results, [[True], [False, "Bluetooth switches changed. Try again."]])
        self.assertFalse((self.home / "calls").exists())

    def test_cold_start_leaves_multiple_bluetooth_switches_alone(self):
        results = self.run_panel("""
            report(provider.canPower)
            provider.togglePower()
        """, rfkill="0 bluetooth blocked unblocked\n1 bluetooth unblocked unblocked\n")
        self.assertEqual(results, [[False]])
        self.assertFalse((self.home / "calls").exists())

    def test_multi_adapter_power_bypasses_global_helper(self):
        results = self.run_panel("""
            provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
            mock.adapters = {values: [mock.radio, {dbusPath: "/org/bluez/hci1"}]}
            provider.togglePower()
            mock.radio.enabled = false
        """, "report(provider.busy, provider.error)")
        self.assert_property("/org/bluez/hci3", "Adapter1 Powered", "false")
        self.assertEqual(results, [[False, ""]])

    def test_helper_can_restore_missing_adapter(self):
        results = self.run_panel("""
            provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
            mock.defaultAdapter = null
            report(provider.canPower)
            provider.togglePower()
        """, """
            mock.defaultAdapter = mock.radio
            report(provider.powered, provider.busy, provider.error)
        """)
        self.assertEqual(results, [[True], [True, False, ""]])
        self.assertEqual((self.home / "calls").read_text(), "on\n")

    def test_helper_power_off_can_remove_adapter(self):
        results = self.run_panel("""
            provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
            provider.togglePower()
            mock.defaultAdapter = null
        """, "report(provider.canPower, provider.busy, provider.error)")
        self.assertEqual(results, [[True, False, ""]])
        self.assertEqual((self.home / "calls").read_text(), "off\n")

    def test_only_own_scan_stops_when_panel_closes(self):
        results = self.run_panel("""
            mock.radio.discovering = true
            page.item.startScan()
            page.enabled = false
            report(page.item.scanning, mock.radio.discovering)
            mock.radio.discovering = false
            page.enabled = true
            button("Scan").activated()
            report(page.item.scanning, mock.radio.discovering)
            page.enabled = false
            report(page.item.scanning, mock.radio.discovering)
        """)
        self.assertEqual(results, [[False, True], [True, True], [False, False]])

    def test_late_discovery_stops_after_panel_and_deadlines_are_gone(self):
        results = self.run_panel("""
            BluetoothService.startup.interval = 20
            BluetoothService.deadline.interval = 60
            mock.radio.delayedScan = true
            page.item.startScan()
            report(page.item.scanning, mock.radio.discovering)
            page.active = false
        """, """
            report(mock.radio.scansStarted, mock.radio.discovering)
        """)
        self.assertEqual(results, [[True, False], [1, False]])
