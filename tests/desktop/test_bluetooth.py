"""Drive the Bluetooth panel in headless Sway with simulated BlueZ devices."""

import json
import shutil
import subprocess
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class BluetoothTest(SwayTest):
    def run_panel(self, scenario, after="", *, reject=False):
        shell = shutil.copytree(ROOT / "native", self.home / "native")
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
        spec: ({id: "bluetooth", power_command: ["bluetoothctl", "power"]})
    }
    Window {
        visible: true
        width: 360; height: 600
        Loader { id: page; width: 318; sourceComponent: provider.panel }
    }
    Timer { interval: 2500; running: true; onTriggered: Qt.quit() }
    function report(...values) { console.log("RESULT", JSON.stringify(values)) }
    function button(label, item = page.item) {
        if (item.visible && item.enabled && item.label === label) return item
        for (const child of item.children) {
            const found = button(label, child)
            if (found) return found
        }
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
        cli = self.home / "bluetoothctl"
        cli.write_text(f"""#!/bin/sh
echo "$*" >> "$HOME/calls"
if [ "$*" = "--timeout 20 scan on" ]; then
    echo $$ > "$HOME/scanner"
    exec sleep 20
fi
exit {int(reject)}
""")
        cli.chmod(0o755)
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        self.env["DBUS_SYSTEM_BUS_ADDRESS"] = f"unix:path={self.home}/no-system-bus"
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(DEFAULTS / "pleat.yaml"))
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env,
                                capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]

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
        self.assertEqual((self.home / "calls").read_text(), "power off\n")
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
        self.assertEqual((self.home / "calls").read_text(), "trust 00:00:00:00:00:02\n")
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
        self.assertEqual((self.home / "calls").read_text(), "power off\n")

    def test_only_own_scan_stops_when_panel_closes(self):
        results = self.run_panel("""
            mock.radio.discovering = true
            page.item.startScan()
            report(page.item.scanning)
            mock.radio.discovering = false
            button("Scan").activated()
            report(page.item.scanning)
        """, """
            mock.radio.discovering = true
            page.enabled = false
            report(page.item.scanning, mock.radio.discovering)
        """)
        self.assertEqual(results, [[False], [True], [False, True]])
        self.assertEqual((self.home / "calls").read_text(), "--timeout 20 scan on\n")
        pid = (self.home / "scanner").read_text().strip()
        self.wait_for(lambda: not Path(f"/proc/{pid}").exists())
