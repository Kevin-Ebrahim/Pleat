"""Exercise the real Network provider and panel with simulated adapters."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot


@unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
class NetworkTest(unittest.TestCase):
    def run_panel(self, scenario, after="", setup="", *, delay=100, reject_radio=False):
        home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        shell = shutil.copytree(ROOT / "ui", home / "ui")
        shutil.copy(Path(__file__).with_name("network_fixture.qml"), shell / "MockService.qml")
        with (shell / "qmldir").open("a") as f:
            print("MockService 1.0 MockService.qml", file=f)
        (shell / "shell.qml").write_text("""
import QtQuick
import Quickshell
import Quickshell.Networking

ShellRoot {
    MockService { id: mock }
    NetworkState { id: provider; service: mock; spec: ({id: "network"}) }
    NetworkState { id: other; service: mock; spec: ({id: "second"}) }
    Window {
        visible: true
        width: 360; height: 600
        Loader {
            id: page
            width: 318
            sourceComponent: provider.panel
        }
        Loader {
            id: second
            active: false
            width: 318
            sourceComponent: other.panel
        }
    }
    function report(...values) { console.log("RESULT", JSON.stringify(values)) }
    Component.onCompleted: {
""" + setup + """
    }
    function labelY(item, label) {
        if (item.visible && item.text === label) return item.mapToItem(page, 0, 0).y
        for (const child of item.children) {
            const y = labelY(child, label)
            if (y !== undefined) return y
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
        interval: """ + str(delay) + """
        onTriggered: {
""" + after + """
            Qt.quit()
        }
    }
}
""")
        nmcli = home / "nmcli"
        nmcli.write_text(f"""#!/bin/sh
case "$*" in
    'radio wifi off') exit {int(reject_radio)} ;;
    '-g IP4.ADDRESS device show test-wifi')
        if [ -f "$HOME/seen" ]; then echo 192.0.2.38/24
        else touch "$HOME/seen"; echo 192.0.2.37/24; fi ;;
    *) exit 2 ;;
esac
""")
        nmcli.chmod(0o755)
        env = dict(HOME=str(home), XDG_RUNTIME_DIR=str(home), QT_QPA_PLATFORM="offscreen",
                   PLEAT_SNAPSHOT=json.dumps(snapshot(DEFAULTS / "pleat.yaml")),
                   PATH=f"{home}:{os.environ['PATH']}", LANG="C.UTF-8")
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True,
                                timeout=5 + delay / 1000)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]

    def test_devices_and_scanner_follow_the_open_page(self):
        results = self.run_panel("""
            report(provider.data.strength, mock.wifi.scannerEnabled, page.item.nearby.map(n => n.name))
            page.enabled = false
            report(mock.wifi.scannerEnabled)
            page.enabled = true
            mock.wired.hasLink = true
            provider.join(mock.cable)
            report(mock.cable.attempts, provider.busy, provider.data.ethernetConnected)
            mock.cable.connected = true
            report(provider.data.linkSpeed, provider.busy, provider.data.wifiConnected)
            provider.leave(mock.wired)
            provider.leave(mock.wifi)
            report(provider.active, provider.busy)
            mock.wifiEnabled = false
            report(provider.radio, provider.busy, mock.wifi.scannerEnabled)
            mock.wifiHardwareEnabled = false
            provider.toggleWifi()
            report(provider.radio, provider.canToggle)
            mock.devices = {values: []}
            report(provider.data.connected, page.item.nearby.length)
""")
        self.assertEqual(results, [
            [88, True, ["Workshop", "Guest", "Terrace", "Campus"]], [False],
            [1, True, False], [1000, False, True], [False, False], [False, False, False],
            [False, False], [False, 0],
        ])

    def test_rejected_radio_request_keeps_networks_visible(self):
        results = self.run_panel("""
            provider.toggleWifi()
""", after="""
            report(provider.radio, provider.busy, !!provider.error, mock.wifi.scannerEnabled,
                   page.item.nearby.length)
""", reject_radio=True, delay=250)
        self.assertEqual(results, [[True, False, True, True, 4]])

    def test_radio_request_waits_for_network_manager(self):
        results = self.run_panel("""
            provider.toggleWifi()
""", after="""
            report(provider.radio, provider.busy)
            mock.wifiEnabled = false
            report(provider.radio, provider.busy, !!provider.error, mock.wifi.scannerEnabled)
""", delay=250)
        self.assertEqual(results, [[True, True], [False, False, False, False]])

    def test_link_loss_releases_controls_without_removing_the_adapter(self):
        results = self.run_panel("""
            mock.wired.hasLink = true
            provider.join(mock.cable)
            report(provider.busy)
            mock.wired.hasLink = false
            report(provider.busy, !!provider.error)
            provider.join(mock.guest)
            report(mock.guest.attempts)
""")
        self.assertEqual(results, [[True], [False, True], [1]])

    def test_overlapping_network_panels_share_scanner(self):
        results = self.run_panel("""
            second.active = true
            page.enabled = false
            report(mock.wifi.scannerEnabled)
            page.enabled = true
            second.active = false
""", after="""
            report(mock.wifi.scannerEnabled)
            page.enabled = false
            report(mock.wifi.scannerEnabled)
""")
        self.assertEqual(results, [[True], [True], [False]])

    def test_same_connection_refreshes_its_address(self):
        results = self.run_panel("""
            report(labelY(page.item, "192.0.2.37") !== undefined)
""", after="""
            report(labelY(page.item, "192.0.2.38") !== undefined)
""", delay=3400)
        self.assertEqual(results, [[True], [True]])

    def test_scanner_released_when_loader_destroys_the_panel(self):
        results = self.run_panel("""
            mock.secure.signalStrength = 0.99
            report(mock.wifi.scannerEnabled, page.item.nearby.map(n => n.name))
            page.active = false
""", after="""
            report(mock.wifi.scannerEnabled)
""")
        self.assertEqual(results, [[True, ["Workshop", "Guest", "Terrace", "Campus"]], [False]])

    def test_late_scan_keeps_existing_rows_in_place(self):
        results = self.run_panel("""
            report(labelY(page.item, "Guest"))
            mock.wifi.networks = {values: [mock.cafe, mock.loft, ...mock.wifi.networks.values]}
""", after="""
            report(labelY(page.item, "Guest"))
""")
        self.assertIsNotNone(results[0][0])
        self.assertEqual(results[0], results[1])

    def test_back_and_non_pointer_selection_settle_an_interrupted_transition(self):
        results = self.run_panel("""
            page.item.select(mock.secure, false, true)
            report(page.item.needsPassword, page.item.slide > 0)
            page.item.goBack(true)
            report(page.item.selected, page.item.slide < 0)
            page.item.select(mock.guest)
            report(page.item.progress, page.item.slide)
            page.item.goBack(true)
""", after="""
            report(page.item.progress, page.item.selected, labelY(page.item, "Guest") !== undefined)
""", delay=300)
        self.assertEqual(results, [[True, True], [None, True], [1, 0], [1, None, True]])

    def test_zero_duration_keeps_pointer_navigation_instant(self):
        results = self.run_panel("""
            provider.spec = {id: "network", popup: {duration: 0}}
            page.item.select(mock.guest, false, true)
            report(page.item.progress, page.item.slide)
            page.item.goBack(true)
            report(page.item.progress, page.item.slide)
""")
        self.assertEqual(results, [[1, 0], [1, 0]])

    def test_feedback_does_not_move_connection_controls(self):
        results = self.run_panel("""
            report(labelY(page.item, "Connect"))
            provider.join(mock.guest)
            mock.guest.connectionFailed(ConnectionFailReason.WifiNetworkLost)
""", after="""
            report(labelY(page.item, "Connect"))
""", setup="page.item.select(mock.guest)")
        self.assertIsNotNone(results[0][0])
        self.assertEqual(results[0], results[1])

    def test_unplug_during_connection(self):
        results = self.run_panel("""
            page.item.select(mock.guest)
            provider.join(mock.guest)
            report(provider.busy)
            mock.devices = {values: []}
            report(provider.busy, !!provider.error, !!page.item.selected, mock.wifi.scannerEnabled)
""")
        self.assertEqual(results, [[True], [False, True, False, False]])

    def test_connection_confirmation_failure_and_retry(self):
        results = self.run_panel("""
            provider.join(mock.office)
            report(mock.office.attempts, provider.busy)
            page.item.select(mock.saved)
            provider.join(mock.saved)
            provider.join(mock.guest)
            report(mock.saved.attempts, mock.guest.attempts, provider.busy, page.item.needsPassword)
            mock.saved.connectionFailed(ConnectionFailReason.NoSecrets)
            report(page.item.needsPassword, provider.busy, !!provider.error)
            provider.join(mock.saved, "example-only")
            report(mock.saved.passwords, provider.busy, JSON.stringify(provider.data).includes("example-only"))
            mock.home.connected = false
            mock.saved.connected = true
            report(provider.busy, provider.data.strength, !!page.item.selected)
            page.item.select(mock.secure)
            report(page.item.needsPassword)
            mock.wifi.networks = {values: [mock.guest, mock.saved]}
            report(!!page.item.selected)
            provider.join(mock.guest)
            mock.guest.connectionFailed(ConnectionFailReason.WifiNetworkLost)
            report(mock.guest.attempts, !!provider.error, provider.busy)
""")
        self.assertEqual(results, [
            [0, False], [1, 0, True, False], [True, False, True], [1, True, False],
            [False, 69, False], [True], [False], [1, True, False],
        ])
