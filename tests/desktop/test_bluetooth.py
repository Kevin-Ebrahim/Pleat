"""Drive the Bluetooth panel offscreen with simulated BlueZ devices."""

import json
import shutil
import subprocess
from pathlib import Path

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import OffscreenTest


class BluetoothTest(OffscreenTest):
    def run_panel(self, scenario, after="", *, setup="", reject=False, rfkill=None, next_rfkill=None, delay=None):
        if delay is None:
            delay = 250 if after else 0
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        shutil.copy(Path(__file__).with_name("bluetooth_fixture.qml"), shell / "MockService.qml")
        with (shell / "qmldir").open("a") as f:
            print("MockService 1.0 MockService.qml", file=f)
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell
import Quickshell.Bluetooth

ShellRoot {
    readonly property bool testingSwitches: """ + json.dumps(rfkill is not None) + """
    MockService { id: mock }
    BluetoothState {
        id: provider
        service: mock
        spec: ({id: "bluetooth"})
    }
    Window {
        visible: true
        width: 360; height: 600
        TestCase { id: keys; when: false }
        Loader { id: header; width: 282; height: 32; sourceComponent: page.item?.panelHeader ?? null }
        Loader { id: page; y: 50; width: 318; sourceComponent: provider.panel; onLoaded: item.presented = true }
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
        return find(item, child => child.enabled && child.label === label)
    }
    function find(item, match) {
        if (!item.visible) return
        if (match(item)) return item
        for (const child of item.children) {
            const found = find(child, match)
            if (found) return found
        }
    }
    Component.onCompleted: {
""" + setup + ("""
        provider.service = null
        provider.spec = {id: "bluetooth", power_command: ["omarchy-bluetooth-power"]}
        provider.refresh()
""" if rfkill is not None else "") + """
    }
    Timer {
        interval: testingSwitches ? 16 : 100
        running: true
        onTriggered: {
            if (provider.switches.running) {
                restart()
                return
            }
""" + scenario + """
            finish.start()
        }
    }
    Timer {
        id: finish
        interval: testingSwitches ? 16 : """ + str(delay) + """
        onTriggered: {
            // Recovery rechecks the switch before it can issue an unblock.
            // A successful unblock stays busy until the adapter returns.
            if (testingSwitches && (provider.switches.running || provider.command.running)) {
                restart()
                return
            }
""" + after + """
            Qt.quit()
        }
    }
}
""")
        pactl = self.home / "pactl"
        pactl.write_text("""#!/bin/sh
if [ "$1" = set-card-profile ]; then
    echo "$*" >> "$HOME/profile_calls"
    sleep 0.08
    if [ -e "$HOME/reject" ]; then exit 1; fi
    echo "$3" > "$HOME/profile"
    exit 0
fi
profile=$(cat "$HOME/profile" 2>/dev/null || echo a2dp-sink)
cat <<EOF
[{"name":"bluez_card.00_00_00_00_00_03","profiles":{"a2dp-sink":{}},"active_profile":"a2dp-sink"},
 {"name":"bluez_card.00_00_00_00_00_01","active_profile":"$profile",
  "profiles":{"off":{},"a2dp-sink":{},"a2dp-sink-sbc":{"priority":500},
              "headset-head-unit":{"priority":5},"headset-head-unit-msbc":{"priority":10},
              "headset-head-unit-cvsd":{"priority":20,"available":false}}}]
EOF
""")
        pactl.chmod(0o755)
        if reject:
            (self.home / "reject").touch()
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
        """, delay=250)
        self.assertEqual(results, [
            [{"available": True, "powered": True, "blocked": False, "discovering": False,
              "connected": True, "connectedCount": 1, "pairedCount": 2, "battery": 84},
             ["Studio Headphones", "Mechanical Keyboard", "Desk Speaker", "Gamepad"]],
            [2, 0, "Phone"], [True, False, None, 0], [False, False],
        ])
        self.assertFalse((self.home / "calls").exists())

    def test_inline_connect_and_discovery(self):
        results = self.run_panel("""
            report(shows("Mechanical Keyboard"), shows("Gamepad"), shows("Search devices"))
            button("Connect").activated(false)
            report(page.item.home, mock.keyboard.lastAction)
            mock.keyboard.connected = true
            button("Pair new device").activated(false)
            report(page.item.scanning, page.item.nearby.map(d => d.name))
        """, """
            report(shows("Gamepad"), shows("Mechanical Keyboard"), shows("Search devices"))
            page.item.select(mock.pad)
            report(page.item.scanning, !!button("Pair"))
            page.item.goBack()
            button("Scan again").activated(false)
            button("Back", header.item).activated(false)
            report(page.item.home, page.item.scanning, mock.radio.scansStarted)
        """)
        self.assertEqual(results, [[True, False, False], [True, "connect"],
                                   [True, ["Desk Speaker", "Gamepad"]], [True, False, True],
                                   [False, True], [True, False, 2]])

    def test_saved_search_and_keyboard_navigation(self):
        results = self.run_panel("""
            report(!!button("Search devices", header.item))
            mock.pad.paired = true
            mock.speaker.bonded = true
            button("Pair new device").forceActiveFocus()
            keys.keyClick(Qt.Key_Return)
            report(page.item.finding)
            mock.radio.enabled = false
            mock.radio.enabled = true
            const search = button("Search devices", header.item)
            search.activated(false)
            page.item.handleEscape()
            report(search.activeFocus, page.item.scanning)
            keys.keyClick(Qt.Key_Return)
            report(page.item.searching, page.item.scanning)
            const field = find(page.item, child => child instanceof PanelField && child.hint === "Search devices")
            field.input.text = "KEY"
            field.accepted()
            report(page.item.selected.name, page.item.progress)
            page.item.goBack()
            report(page.item.searching, field.input.text)
            page.item.goBack()
            report(page.item.searching, field.input.text)
            report(search.activeFocus)
            search.activated(false)
            mock.pad.paired = false
            page.item.handleEscape()
            report(search.visible, page.item.activeFocus)
        """)
        self.assertEqual(results, [[False], [True], [True, False], [True, False],
                                   ["Mechanical Keyboard", 1], [True, "KEY"], [False, ""],
                                   [True], [False, True]])

    def test_battery_warning_and_missing_level(self):
        results = self.run_panel("""
            for (const level of [0, 0.1, 0.11, 0.2, 0.21]) {
                mock.headphones.battery = level
                const battery = find(page.item, child => child instanceof BluetoothBattery)
                report(battery.level, Qt.colorEqual(battery.tint, Style.palette.battery_critical),
                    Qt.colorEqual(battery.tint, Style.palette.battery_low), Qt.colorEqual(battery.tint, Style.ink))
            }
            page.item.select(mock.headphones)
            mock.headphones.battery = 0.1
            const reading = find(page.item, child => child instanceof BluetoothBattery)
            report(Qt.colorEqual(reading.tint, Style.config.theme.palette.red))
            mock.headphones.batteryAvailable = false
            report(shows("Connected"), shows("10%"))
        """)
        self.assertEqual(results, [[0, True, False, False], [10, True, False, False],
                                   [11, False, True, False], [20, False, True, False],
                                   [21, False, False, True], [True], [True, False]])

    def test_rename_waits_for_bluez(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            const rename = button("Rename", header.item)
            rename.activated(false)
            page.item.handleEscape()
            report(rename.activeFocus)
            rename.activated(false)
            const field = find(page.item, child => child.hint === "Device name")
            report(field.input.text)
            field.input.text = '  My "keys"  '
            button("Save name", header.item).activated(false)
        """, """
            report(provider.busy, page.item.editing, mock.keyboard.name)
            mock.keyboard.name = 'My "keys"'
            report(provider.busy, page.item.editing, provider.error)
        """)
        self.assert_property("/org/bluez/hci3/dev_00_00_00_00_00_02", "Device1 Alias", json.dumps('My "keys"'))
        self.assertEqual(results, [[True], ["Mechanical Keyboard"], [True, True, "Mechanical Keyboard"],
                                   [False, False, ""]])

    def test_rename_rejection_keeps_editor_open(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Rename", header.item).activated(false)
            const field = find(page.item, child => child.hint === "Device name")
            field.input.text = "Keys"
            field.accepted()
        """, """
            report(provider.busy, page.item.editing, mock.keyboard.name, provider.error)
            page.item.goBack()
            report(page.item.editing, provider.error)
        """, reject=True)
        self.assertEqual(results, [[False, True, "Mechanical Keyboard", "Rename failed"], [False, ""]])

    def test_profile_change_uses_selected_headset_and_best_available_codec(self):
        results = self.run_panel("""
            const selector = find(page.item, child => child instanceof BluetoothProfile)
            report(selector.displayText, selector.options.map(p => p.id))
            selector.activated(1)
            report(selector.pending, selector.displayText, selector.profiles.current)
        """, """
            const selector = find(page.item, child => child instanceof BluetoothProfile)
            report(selector.displayText, selector.pending, selector.rejected)
        """, setup="page.item.select(mock.headphones)")
        self.assertEqual(results, [["Music", ["a2dp-sink", "headset-head-unit-msbc"]],
                                   [True, "Headset + mic", "a2dp-sink"],
                                   ["Headset + mic", False, False]])
        self.assertEqual((self.home / "profile_calls").read_text(),
                         "set-card-profile bluez_card.00_00_00_00_00_01 headset-head-unit-msbc\n")

    def test_headset_change_survives_closing_details(self):
        results = self.run_panel("""
            find(page.item, child => child instanceof BluetoothProfile).activated(1)
            page.item.goBack()
        """, "report(provider.profiles.address, provider.profiles.pending)",
            setup="page.item.select(mock.headphones)")
        self.assertEqual(results, [["", False]])
        self.assertEqual((self.home / "profile").read_text().strip(), "headset-head-unit-msbc")

    def test_reopened_headset_reports_rejected_change(self):
        results = self.run_panel("""
            find(page.item, child => child instanceof BluetoothProfile).activated(1)
            page.active = false
            page.active = true
            page.item.select(mock.headphones)
        """, 'report(shows("Music"), shows("Change failed"))',
            setup="page.item.select(mock.headphones)", reject=True)
        self.assertEqual(results, [[True, True]])

    def test_profile_rejection_keeps_current_mode(self):
        results = self.run_panel("""
            find(page.item, child => child instanceof BluetoothProfile).activated(1)
        """, """
            report(shows("Music"), shows("Change failed"))
        """, setup="page.item.select(mock.headphones)", reject=True)
        self.assertEqual(results, [[True, True]])

    def test_speaker_with_only_one_profile_hides_selector(self):
        results = self.run_panel("""
            mock.speaker.connected = true
            page.item.select(mock.speaker)
        """, 'report(shows("Connected"), shows("Audio profile"))')
        self.assertEqual(results, [[True, False]])

    def test_connection_rejection_retry_and_adapter_loss(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Connect").activated(false)
            provider.request(mock.headphones, "disconnect")
            report(mock.keyboard.lastAction, mock.headphones.lastAction, provider.busy)
            mock.keyboard.state = BluetoothDeviceState.Disconnected
            report(provider.error, provider.busy)
            button("Connect").activated(false)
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

    def test_keyboard_back_interrupts_the_return_to_discovery(self):
        results = self.run_panel("""
            button("Pair new device").activated(false)
            page.item.select(mock.pad, true)
            report(page.item.slide > 0, !!button("Pair"))
            page.item.goBack(true)
            report(page.item.finding, page.item.slide < 0)
            page.item.goBack()
            report(page.item.home, page.item.progress, page.item.slide)
        """)
        self.assertEqual(results, [[True, True], [True, True], [True, 1, 0]])

    def test_copy_and_forget_feedback_follow_the_selected_device(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Copy address").activated(false)
            report(Quickshell.clipboardText === mock.keyboard.address, !!button("Copied"))
            page.item.select(mock.headphones)
            report(!!button("Copy address"))
            button("Forget…").activated(false)
            report(shows("Forget and disconnect?"), button("Keep").activeFocus)
            mock.headphones.connected = false
            report(!!button("Forget…"), mock.headphones.lastAction)
        """)
        self.assertEqual(results, [[True, True], [True], [True, True], [True, ""]])

    def test_keep_cancels_confirmation_during_navigation(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard, true)
            report(page.item.slide > 0)
            const forget = button("Forget…")
            forget.activated(true)
            report(page.item.progress, button("Keep").labelOpacity, button("Forget").labelOpacity)
            button("Keep").activated(false)
            report(mock.keyboard.lastAction, button("Forget…").labelOpacity)
            forget.activated(false)
            report(button("Keep").labelOpacity)
            button("Forget").activated(false)
            report(mock.keyboard.lastAction)
        """)
        self.assertEqual(results, [[True], [1, 0, 0], ["", 1], [1], ["forget"]])

    def test_pair_cancel_and_confirm_forget(self):
        results = self.run_panel("""
            page.item.select(mock.pad)
            button("Pair").activated(false)
            page.item.goBack()
            button("Pairing…").activated(false)
            button("Cancel").activated(false)
            report(mock.pad.lastAction, provider.busy, provider.error)
            button("Pair").activated(false)
            mock.pad.paired = true
            mock.pad.pairing = false
            button("Forget…").activated(false)
            button("Keep").activated(false)
            report(mock.pad.lastAction, mock.pad.trusted, provider.busy)
            button("Forget…").activated(false)
            button("Forget").activated(false)
            mock.radio.devices = {values: [mock.keyboard]}
            report(mock.pad.lastAction, provider.busy, provider.error, page.item.selected)
        """)
        self.assertEqual(results, [["cancel", False, ""], ["pair", False, False],
                                   ["forget", False, "", None]])

    def test_switch_stays_lit_and_ignores_repeat_presses_while_power_changes(self):
        results = self.run_panel("""
            const toggle = find(page.item, i => i instanceof RadioToggle)
            const mark = find(toggle, i => i instanceof SwitchMark)
            let presses = 0
            toggle.toggled.connect(() => ++presses)
            mock.radio.enabled = false
            toggle.activate(true)
            mock.radio.state = BluetoothAdapterState.Enabling
            toggle.activate(true)
            report(mark.opacity, toggle.label, presses)
            mock.radio.enabled = true
            mock.radio.state = BluetoothAdapterState.Enabled
        """, """
            const toggle = find(page.item, i => i instanceof RadioToggle)
            report(toggle.checked, toggle.busy)
            provider.hardwareBlocked = true
            report(toggle.enabled)
        """)
        self.assertEqual(results, [[1, "Turning on…", 1], [True, False], [False]])
        self.assert_property("/org/bluez/hci3", "Adapter1 Powered", "true")

    def test_rejected_power_change_preserves_devices(self):
        results = self.run_panel("provider.togglePower()", """
            report(provider.powered, provider.busy, provider.error, page.item.devices.length)
        """, reject=True)
        self.assert_property("/org/bluez/hci3", "Adapter1 Powered", "false")
        self.assertEqual(results, [[True, False, "Power change failed", 4]])

    def test_connected_row_focus_is_immediate_and_fades_back_without_flashing(self):
        samples = self.run_panel("""
            const row = find(page.item, item => item instanceof DeviceRow && item.connected)
            function sample() {
                const c = Qt.tint(Style.paper, row.color)
                report(...[c.r, c.g, c.b].map(v => Math.round(255 * v)))
            }
            sample()
            row.forceActiveFocus()
            report(row.activeFocus, Qt.colorEqual(row.color, Style.line))
            sample()
            row.colorChanged.connect(sample)
            button("Pair new device").forceActiveFocus()
        """, delay=250)
        rest, focused, highlight, *fade = samples
        self.assertEqual(focused, [True, True])
        self.assertGreater(len(fade), 1, samples)
        for start, end, channel in zip(highlight, rest, zip(*fade)):
            self.assertAlmostEqual(channel[-1], end, delta=1)
            self.assertGreaterEqual(min(channel), min(start, end) - 1)
            self.assertLessEqual(max(channel), max(start, end) + 1)

    def test_full_width_controls_share_the_same_edges(self):
        results = self.run_panel("""
            const power = find(page.item, item => item instanceof RadioToggle)
            const device = find(page.item, item => item instanceof DeviceRow && item.connected)
            const pair = button("Pair new device")
            for (const row of [power, device, pair])
                report(row.mapToItem(page, 0, 0).x, row.width === page.width)
            page.item.select(mock.keyboard)
            const trust = button("Trusted")
            report(trust.mapToItem(page, 0, 0).x, trust.width === page.width)
        """)
        self.assertEqual(results, [[0, True]] * 4)

    def test_trust_waits_for_bluez(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            const trust = button("Trusted")
            report(trust.checked)
            trust.activate(true)
        """, """
            report(provider.busy, mock.keyboard.trusted)
            mock.keyboard.trusted = true
            report(provider.busy, provider.error, button("Trusted").checked)
        """)
        self.assert_property("/org/bluez/hci3/dev_00_00_00_00_00_02", "Device1 Trusted", "true")
        self.assertEqual(results, [[False], [True, False], [False, "", True]])

    def test_lost_device_releases_controls_for_power_change(self):
        results = self.run_panel("""
            page.item.select(mock.keyboard)
            button("Connect").activated(false)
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
        """, delay=250)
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
            page.item.presented = false
            report(page.item.scanning, mock.radio.discovering)
            mock.radio.discovering = false
            page.item.presented = true
            button("Pair new device").activated(false)
            report(page.item.scanning, mock.radio.discovering)
            page.item.presented = false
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
