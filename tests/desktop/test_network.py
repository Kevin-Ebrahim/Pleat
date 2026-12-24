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
    def run_panel(self, scenario, after="", setup="", *, delay=None, reject_radio=False, link_delay=0,
                  active_uuid="11111111-1111-1111-1111-111111111111", next_uuid=None, usb_uuid="", next_usb_uuid=None):
        if delay is None:
            delay = 100 if after else 0
        home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        shell = shutil.copytree(ROOT / "ui", home / "ui")
        shutil.copy(Path(__file__).with_name("network_fixture.qml"), shell / "MockService.qml")
        with (shell / "qmldir").open("a") as f:
            print("MockService 1.0 MockService.qml", file=f)
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell
import Quickshell.Networking

ShellRoot {
    MockService { id: mock }
    NetworkState { id: provider; service: mock; spec: ({id: "network"}) }
    NetworkState { id: other; service: mock; spec: ({id: "second"}) }
    Window {
        visible: true
        width: 360; height: 600
        TestCase { id: keys; when: false }
        Loader {
            id: page
            Keys.onEscapePressed: event => event.accepted = item.handleEscape()
            width: 318
            sourceComponent: provider.panel
            onLoaded: item.presented = true
        }
        Loader {
            id: second
            active: false
            width: 318
            sourceComponent: other.panel
            onLoaded: item.presented = true
        }
    }
    function report(...values) { console.log("RESULT", JSON.stringify(values)) }
    Component.onCompleted: {
""" + setup + """
    }
    function find(predicate, item = page.item) {
        if (item.visible && predicate(item)) return item
        for (const child of item.children) {
            const found = find(predicate, child)
            if (found) return found
        }
    }
    function press(label) {
        const button = find(item => item.enabled && item.label === label)
        button.activated(false)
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
        if next_uuid is None:
            next_uuid = active_uuid
        if next_usb_uuid is None:
            next_usb_uuid = usb_uuid
        nmcli = home / "nmcli"
        nmcli.write_text(f"""#!/bin/sh
case "$*" in
    'radio wifi off') exit {int(reject_radio)} ;;
    '-t -e no -f GENERAL.DEVICE,GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY device show')
        echo 'GENERAL.DEVICE:usb-wifi'
        if [ -f "$HOME/seen" ]; then echo 'GENERAL.CON-UUID:{next_usb_uuid}'
        else echo 'GENERAL.CON-UUID:{usb_uuid}'; fi
        echo 'IP4.GATEWAY:192.0.2.99'
        echo 'GENERAL.DEVICE:test-wifi'
        sleep {link_delay}
        if [ -f "$HOME/seen" ]; then echo 'GENERAL.CON-UUID:{next_uuid}'
        else echo 'GENERAL.CON-UUID:{active_uuid}'; fi
        echo IP4.GATEWAY:192.0.2.1
        if [ -f "$HOME/seen" ]; then echo 'IP4.ADDRESS[1]:192.0.2.38/24'
        else touch "$HOME/seen"; echo 'IP4.ADDRESS[1]:192.0.2.37/24'; fi ;;
    '-t -e no -f UUID,TYPE,NAME connection show')
        echo '11111111-1111-1111-1111-111111111111:802-11-wireless:Studio 5G'
        echo '22222222-2222-2222-2222-222222222222:802-11-wireless:Library: guest'
        echo '33333333-3333-3333-3333-333333333333:802-3-ethernet:Office' ;;
    '-w 8 connection delete uuid 22222222-2222-2222-2222-222222222222') touch "$HOME/deleted"; exit 0 ;;
    '-g IN-USE device wifi list ifname test-wifi --rescan yes') exit 0 ;;
    *) exit 2 ;;
esac
""")
        nmcli.chmod(0o755)
        iw = home / "iw"
        iw.write_text("#!/bin/sh\necho 'freq: 5220'\necho 'tx bitrate: 433.3 MBit/s MCS 9'\n")
        iw.chmod(0o755)
        env = dict(HOME=str(home), XDG_RUNTIME_DIR=str(home), QT_QPA_PLATFORM="offscreen",
                   PLEAT_SNAPSHOT=json.dumps(snapshot(DEFAULTS / "pleat.yaml")),
                   PATH=f"{home}:{os.environ['PATH']}", LANG="C.UTF-8")
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True,
                                timeout=5 + delay / 1000)
        self.deleted = (home / "deleted").exists()
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]

    def test_devices_and_scanner_follow_the_open_page(self):
        results = self.run_panel("""
            report(provider.data.strength, mock.wifi.scannerEnabled, page.item.nearby.map(n => n.name))
            page.item.presented = false
            report(mock.wifi.scannerEnabled)
            page.item.presented = true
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
            page.item.presented = false
            report(mock.wifi.scannerEnabled)
            page.item.presented = true
            second.active = false
""", after="""
            report(mock.wifi.scannerEnabled)
            page.item.presented = false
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

    def test_copy_feedback_follows_the_address_and_expires(self):
        results = self.run_panel("""
            press("Connection details for Studio 5G")
            press("Copy IP address")
            report(Quickshell.clipboardText, !!find(item => item.label === "Copied"))
            provider.info.address = "192.0.2.51"
            report(!!find(item => item.label === "Copy IP address"))
            press("Copy Gateway")
            report(Quickshell.clipboardText, !!find(item => item.label === "Copied"))
""", after="""
            report(!!find(item => item.label === "Copy Gateway"))
""", delay=1300)
        self.assertEqual(results, [["192.0.2.37", True], [True], ["192.0.2.1", True], [True]])

    def test_escape_cancels_forget_before_leaving_details(self):
        results = self.run_panel("""
            page.width = 240 - 42
            page.item.showDetails(null, true)
            const forget = find(item => item.label === "Forget…")
            keys.mouseClick(forget)
            const warning = find(item => item.text === "Forget and disconnect?")
            report(page.item.progress, forget.label, forget.labelOpacity, warning.paintedWidth <= warning.width)
            keys.keyClick(Qt.Key_Escape)
            report(page.item.details, forget.label, forget.activeFocus, forget.labelOpacity)
            keys.keyClick(Qt.Key_Space)
            report(forget.label, forget.labelOpacity)
            keys.keyClick(Qt.Key_Escape)
            keys.keyClick(Qt.Key_Escape)
            report(page.item.details, provider.busy, mock.home.connected)
""", delay=100)
        self.assertEqual(results, [[1, "Keep", 0, True], [True, "Forget…", True, 1],
                                   ["Keep", 1], [False, False, True]])
        self.assertFalse(self.deleted)

    def test_details_follow_the_current_connection(self):
        results = self.run_panel("""
            press("Connection details for Studio 5G")
            report(page.item.details, page.item.progress, ...["192.0.2.1", "5220 MHz", "433.3 Mbit/s", "WPA2"]
                   .map(value => labelY(page.item, value) !== undefined))
            press("Forget…")
            report(provider.busy, mock.home.connected, !!find(item => item.label === "Keep"))
            press("Keep")
            press("Disconnect")
            report(page.item.details, mock.home.connected, provider.busy)
""")
        self.assertEqual(results, [[True, 1, True, True, True, True], [False, True, True], [False, False, False]])

    def test_connect_hover_strengthens_the_resting_tint(self):
        results = self.run_panel("""
            page.item.showDetails(provider.info.profiles.find(entry => entry.name === "Library: guest"))
            const button = find(item => item.label === "Connect")
            const rest = Qt.alpha(button.color, 1)
            const opacity = button.color.a
            button.colorChanged.connect(() => {
                const fill = button.color
                report(Qt.colorEqual(Qt.alpha(fill, 1), rest), fill.a / opacity)
            })
            find(item => item instanceof WifiDetails).forceLayout()
            keys.mouseMove(button, 20, 15)
""", delay=350)
        self.assertTrue(results)
        for same_tint, strength in results:
            self.assertTrue(same_tint)
            self.assertTrue(1 <= strength <= 2.01)
        self.assertAlmostEqual(max(strength for _, strength in results), 2, places=2)

    def test_pointer_keep_and_back_leave_keyboard_focus_off_controls(self):
        results = self.run_panel("""
            press("Saved (2)")
""", after="""
            keys.mouseClick(find(item => item.label === "Forget Library: guest"))
            keys.mouseClick(find(item => item.label === "Keep"))
            report(find(item => item.label === "Forget…").activeFocus)
            page.item.backFromDetails(true)
            report(!!find(item => item instanceof DeviceRow && item.activeFocus))
            find(item => item.label === "Search Wi-Fi").forceActiveFocus()
            keys.mouseClick(find(item => item instanceof SwitchMark))
            report(provider.operation, page.item.activeFocus)
""")
        self.assertEqual(results, [[False], [False], ["disable", True]])

    def test_wifi_switch_ignores_row_clicks_and_accepts_keyboard_input(self):
        results = self.run_panel("""
            const row = find(item => item instanceof RadioToggle)
            keys.mouseClick(row, 50, 18)
            report(provider.busy)
            keys.mouseClick(row)
            report(provider.busy)
            const control = row.nextItemInFocusChain(true)
            control.forceActiveFocus()
            keys.keyClick(Qt.Key_Space)
            report(provider.operation, control.activeFocus)
""")
        self.assertEqual(results, [[False], [False], ["disable", True]])

    def test_saved_trash_opens_confirmation_for_the_chosen_profile(self):
        results = self.run_panel("""
            report(!!find(item => item.icon === "󰆴"))
            press("Saved (2)")
""", after="""
            const trash = find(item => item.label === "Forget Studio 5G")
            keys.mouseClick(trash)
            report(page.item.profile?.name, !!find(item => item.text === "Forget this network and disconnect?"))
            keys.keyClick(Qt.Key_Escape)
            keys.keyClick(Qt.Key_Escape)
            keys.keyClick(Qt.Key_Down)
            keys.keyClick(Qt.Key_Delete)
            report(page.item.profile?.name, !!find(item => item.label === "Keep" && item.activeFocus))
            report(provider.busy, mock.home.connected)
""")
        self.assertEqual(results, [[False], ["Studio 5G", True], ["Library: guest", True], [False, True]])
        self.assertFalse(self.deleted)

    def test_saved_profiles_filter_and_forget_only_after_confirmation(self):
        results = self.run_panel("""
            press("Saved (2)")
            press("Search Wi-Fi")
            const field = find(item => item.hint === "Search saved")
            field.input.text = "LIBRARY"
            field.accepted()
            report(page.item.details, page.item.profile.name)
            press("Forget…")
            report(provider.busy, !!find(item => item.label === "Forget"))
            press("Forget")
            report(provider.operation)
""", after="""
            report(page.item.details, provider.busy, provider.error, mock.home.connected)
""", delay=200)
        self.assertEqual(results, [[True, "Library: guest"], [False, True], ["forget"], [False, False, "", True]])

    def test_forget_checks_other_adapters_before_warning_and_deleting(self):
        library = "22222222-2222-2222-2222-222222222222"
        for active in (True, False):
            with self.subTest(already_connected=active):
                results = self.run_panel("""
                    press("Saved (2)")
                    const list = find(item => item instanceof SearchList)
                    list.choose(list.results.find(entry => entry.name === "Library: guest"))
                    press("Forget…")
                    report(!!find(item => item.text === "Forget this network and disconnect?"))
                    press("Forget")
""", after="""
                    report(!!provider.error, mock.home.connected)
""", usb_uuid=library if active else "", next_usb_uuid=library, delay=250)
                self.assertEqual(results, [[active], [not active, True]])
                self.assertEqual(self.deleted, active)

    def test_forget_checks_disconnected_adapter(self):
        self.run_panel("""
            press("Saved (2)")
            const list = find(item => item instanceof SearchList)
            list.choose(list.results.find(entry => entry.name === "Library: guest"))
            press("Forget…")
            press("Forget")
""", setup="mock.home.connected = false", active_uuid="", delay=250)
        self.assertTrue(self.deleted)

    def test_forget_rechecks_profile_even_on_the_same_network(self):
        for uuid in ("22222222-2222-2222-2222-222222222222", ""):
            with self.subTest(uuid=uuid):
                results = self.run_panel("""
                    press("Saved (2)")
                    const list = find(item => item instanceof SearchList)
                    list.choose(list.results.find(entry => entry.name === "Library: guest"))
                    press("Forget…")
                    report(!!find(item => item.text === "Forget this saved network?"))
                    press("Forget")
""", after="""
                    report(page.item.details, provider.busy, !!provider.error)
                    if (provider.info.identityKnown) {
                        press("Forget…")
                        report(!!find(item => item.text === "Forget this network and disconnect?"))
                    } else report(find(item => item.label === "Forget…").enabled)
""", next_uuid=uuid, delay=250)
                self.assertFalse(self.deleted)
                self.assertEqual(results, [[True], [True, False, True], [bool(uuid)]])

    def test_saved_profile_waits_for_active_identity(self):
        results = self.run_panel("""
            press("Saved (2)")
            const list = find(item => item instanceof SearchList)
            list.choose(list.results.find(entry => entry.name === "Studio 5G"))
            report(find(item => item.label === "Forget…").enabled, !!find(item => item.enabled && item.label === "Connect"))
""", after="""
            press("Forget…")
            report(!!find(item => item.text === "Forget this network and disconnect?"))
""", link_delay=0.35, delay=550)
        self.assertEqual(results, [[False, False], [True]])

    def test_connecting_invalidates_saved_forget_confirmation(self):
        results = self.run_panel("""
            press("Saved (2)")
            const list = find(item => item instanceof SearchList)
            list.choose(list.results.find(entry => entry.name === "Studio 5G"))
            press("Forget…")
            report(!!find(item => item.label === "Forget"))
            mock.home.connected = true
""", setup="mock.home.connected = false", after="""
            report(!!find(item => item.label === "Forget"), !!find(item => item.label === "Disconnect"))
""")
        self.assertEqual(results, [[True], [False, True]])

    def test_failed_saved_activation_keeps_the_current_network(self):
        results = self.run_panel("""
            press("Saved (2)")
            const list = find(item => item instanceof SearchList)
            list.choose(list.results.find(entry => entry.name === "Library: guest"))
            press("Connect")
            report(provider.operation)
""", after="""
            report(page.item.details, !!provider.error, provider.busy, mock.home.connected)
""", delay=200)
        self.assertEqual(results, [["activate"], [True, True, False, True]])

    def test_discovery_keeps_keyboard_selection_with_the_network(self):
        for removed, expected in (("saved", "Terrace"), ("secure", None)):
            results = self.run_panel("""
                const list = find(item => item instanceof SearchList)
                list.focusResults()
                keys.keyClick(Qt.Key_Down)
                keys.keyClick(Qt.Key_Down)
                mock.wifi.networks = {values: mock.wifi.networks.values.filter(n => n !== mock.REMOVED)}
            """.replace("REMOVED", removed), after="""
                keys.keyClick(Qt.Key_Return)
                report(page.item.selected?.name ?? null)
            """)
            self.assertEqual(results, [[expected]])

    def test_search_edits_reset_selection_and_disabled_rows_cannot_activate(self):
        results = self.run_panel("""
            press("Search Wi-Fi")
            const list = find(item => item instanceof SearchList)
            const field = list.searchField
            list.focusResults()
            keys.keyClick(Qt.Key_Down)
            field.input.text = "terr"
            list.canChoose = () => false
            field.accepted()
            list.focusResults()
            keys.keyClick(Qt.Key_Return)
            report(page.item.selected?.name ?? null)
            list.canChoose = () => true
            keys.keyClick(Qt.Key_Return)
            report(page.item.selected?.name ?? null)
        """)
        self.assertEqual(results, [[None], ["Terrace"]])

    def test_search_and_rescan_preserve_the_selected_network(self):
        results = self.run_panel("""
            press("Refresh networks")
            press("Search Wi-Fi")
            const field = find(item => item.hint === "Search Wi-Fi" && item.input)
            field.input.text = "terr"
            field.accepted()
            report(page.item.selected.name, page.item.needsPassword)
""", after="""
            page.item.goBack()
            const list = find(item => item instanceof SearchList)
            report(list.results.map(entry => entry.name), provider.error)
            press("Close search")
            report(list.results.length)
""", delay=200)
        self.assertEqual(results, [["Terrace", True], [["Terrace"], ""], [4]])

    def test_traffic_uses_elapsed_time_and_resets_on_exit(self):
        results = self.run_panel("""
            page.item.showDetails()
            const traffic = find(item => item instanceof WifiTraffic)
            traffic.sample("test-wifi: 100 0 0 0 0 0 0 0 50", 1000)
            traffic.sample("test-wifi: 2148 0 0 0 0 0 0 0 562", 3000)
            report(traffic.sampling, traffic.samples)
            traffic.sample("test-wifi: 2404 0 0 0 0 0 0 0 1074", 4000)
            report(!!find(item => item.text === "Peak 1.0 KiB/s"), !!find(item => item.text === "Peak 512 B/s"))
            traffic.sample("test-wifi: 0 0 0 0 0 0 0 0 0", 5000)
            report(traffic.samples.length)
            page.item.closeDetails()
            report(traffic.sampling, traffic.previous)
""")
        self.assertEqual(results, [[True, [{"down": 1024, "up": 256}]], [True, True], [0], [False, None]])

    def test_scanner_released_when_loader_destroys_the_panel(self):
        results = self.run_panel("""
            mock.secure.signalStrength = 0.99
            report(mock.wifi.scannerEnabled, page.item.nearby.map(n => n.name))
            page.active = false
""", after="""
            report(mock.wifi.scannerEnabled, provider.info.iface)
""")
        self.assertEqual(results, [[True, ["Workshop", "Guest", "Terrace", "Campus"]], [False, ""]])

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

    def test_details_resize_with_pointer_navigation_and_settle_on_interruption(self):
        results = self.run_panel("""
            const panel = page.item
            const home = panel.implicitHeight
            panel.showDetails()
            const details = panel.implicitHeight
            panel.closeDetails()
            report(home !== details, panel.implicitHeight === home)
            panel.showDetails(null, true)
            report(panel.slide > 0, panel.implicitHeight === home)
            panel.closeDetails()
            report(panel.progress, panel.implicitHeight === home)
            panel.showDetails(null, true)
            provider.spec = {id: "network", popup: {duration: 0}}
            report(panel.progress, panel.implicitHeight === details)
""")
        self.assertEqual(results, [[True, True], [True, True], [1, True], [1, True]])

    def test_reduced_motion_fades_details_without_sliding_or_resizing(self):
        results = self.run_panel("""
            const panel = page.item
            panel.showDetails()
            const details = panel.implicitHeight
            panel.closeDetails()
            panel.showDetails(null, true)
            report(panel.progress, panel.slide, panel.implicitHeight === details)
""", after="""
            report(page.item.progress, page.item.slide)
""", setup="""
            const config = Object.assign({}, Style.config, {reduced: true})
            LiveConfig.snapshot = Object.assign({}, LiveConfig.snapshot, {config})
""", delay=250)
        self.assertEqual(results, [[0, 0, True], [1, 0]])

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
