"""Drive the brightness panel and bar with private brightnessctl devices."""

import json
import shutil
import time

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class BrightnessTest(SwayTest):
    def set_devices(self, devices):
        # A concurrent popup refresh must never see a truncated list.
        staging = self.home / "devices.tmp"
        staging.write_text(devices)
        staging.replace(self.home / "devices")

    def launch(self, devices, overrides="{}", islands="[{widgets: [brightness, audio]}]"):
        self.set_devices(devices)
        self.calls = self.home / "calls"
        cli = self.home / "brightnessctl"
        cli.write_text("""#!/bin/sh
cd "$HOME" || exit 1
if [ "$*" = "-m -l" ]; then
    [ -f unreadable ] && exit 1
    if [ ! -s devices ]; then
        echo 'Failed to read any devices.' >&2
        exit 1
    fi
    cat devices
    exit
fi
echo "$*" >> calls
[ -f reject ] && exit 1
[ -f ignore ] && exit 0
awk -F, -v OFS=, -v name="$4" -v kind="$2" -v level="$6" '
    $1 == name && $2 == kind { $3 = level; $4 = int(100 * level / $5) "%" }
    { print }
' devices > new && mv new devices
""")
        cli.chmod(0o755)
        selector = self.home / "omarchy-hw-display"
        selector.write_text("#!/bin/sh\necho panel\n")
        selector.chmod(0o755)
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        self.env["DBUS_SYSTEM_BUS_ADDRESS"] = f"unix:path={self.home}/no-system-bus"
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: " + islands + "\nwidgets:\n  brightness: " + overrides)
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const widget = bar.findWidget("brightness")
                const light = widget.provider
                function control(label, item = widget.page.item) {
                    if (item.visible && item.label === label) return item
                    for (const child of item.children) {
                        const match = control(label, child)
                        if (match) return match
                    }
                }
                const automation = light.automation
                const prefs = automation.prefs
                if (action.startsWith("type ")) {
                    const input = widget.page.Window.activeFocusItem
                    input.text = action.slice(5)
                    input.accepted()
                    return ""
                }
                switch (action) {
                case "fine": for (let i = 0; i < 6; ++i) light.scroll(20, true); break
                case "fine drag": {
                    const track = control("Display")
                    track.dragRatio = track.fraction
                    track.lastX = 0
                    for (const x of [0.25, 0.5, 1])
                        track.move({x: x * (track.width - track.thumbSize), modifiers: Qt.ShiftModifier})
                    break
                }
                case "editable": control("Edit Display brightness").activated(false); break
                case "escape":
                    keys.keyClick(Qt.Key_Escape)
                    return widget.page.Window.activeFocusItem?.label ?? ""
                case "delay": return String(prefs.idleMinutes)
                case "delay arrows":
                    control("Off").forceActiveFocus()
                    keys.keyClick(Qt.Key_Left)
                    if (!control("10 min").activeFocus || prefs.idleMinutes !== 10) return "left failed"
                    keys.keyClick(Qt.Key_Right)
                    return control("Off").activeFocus && !prefs.idleMinutes ? "ok" : "right failed"
                case "remember":
                    automation.power = "ac"
                    prefs.remember = true
                    break
                case "ac": case "battery": automation.power = action; break
                case "idle": prefs.idleMinutes = 2; automation.idle = true; break
                case "wake": automation.idle = false; break
                case "disable": prefs.idleMinutes = 0; break
                case "levels": return JSON.stringify([automation.source, prefs.ac, prefs.battery, prefs.restore])

                case "open": togglePopup("brightness"); break
                case "visible": return String(widget.page.visible)
                case "meter": return String(bar.islandFeedback.showing)
                case "arrow": control("Display").nudge(1); break
                case "wheel": for (let i = 0; i < 6; ++i) control("Keyboard").scroll(20); break
                case "midpoint": control("Display").seek(0.5); break
                case "presets": return JSON.stringify(control("50%").parent.children
                    .filter(item => item.label).map(item => [item.label, item.Accessible.selected]))
                case "selected": return String(control("25%").Accessible.selected)
                case "refresh": light.refresh(); break
                case "up": light.scroll(60); light.scroll(60); break
                case "down": light.scroll(-120); break
                case "reverse": light.scroll(120); light.scroll(-120); break
                case "reverseLow": light.scroll(-120); light.scroll(120); break
                case "drag": for (let i = 1; i <= 90; ++i) light.display.setLevel(i); break
                case "minimum": light.display.setLevel(0); break
                case "off": light.keyboard.setLevel(0); break
                case "high": light.keyboard.setLevel(2); break
                default: control(action).activated(false)
                }
                return ""
            }
        """))
        self.start_shell()

    def start_shell(self):
        self.host = self.start("qs", "-n", "-p", self.home / "ui")
        self.wait_for(lambda: self.ipc("status").returncode == 0)

    def drive(self, action):
        result = self.ipc("drive", action)
        result.check_returncode()
        if action == "open":
            self.wait_for(lambda: self.drive("visible") == "true")
        return result.stdout.strip()

    def expect(self, percent, keys=None, failed=False):
        def matches():
            state = json.loads(self.ipc("status").stdout)
            widget = state["widgets"][0]
            data = widget["brightness"]
            if (data["percent"], data["keyboardLevel"], widget["failed"]) == (percent, keys, failed):
                return state
        return self.wait_for(matches)

    def test_island_only_reports_confirmed_display_adjustments(self):
        self.launch("screen,backlight,40,40%,100\n", islands="""
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [media], feedback: [brightness], feedback_ms: 800}
  - widgets: [brightness, audio, media]""")
        idle = self.expect(40)["layout"]["islands"]
        deadline = str(int(time.time() * 1000) + 5000)
        self.assertEqual(self.ipc("showOsd", "audio", "65", deadline).stdout.strip(), "fallback")
        self.assertEqual(self.ipc("showOsd", "brightness", "65", "0").stdout.strip(), "fallback")
        self.assertEqual(self.drive("meter"), "false")
        self.assertEqual(self.ipc("showOsd", "brightness", "65", deadline).stdout.strip(), "shown")
        self.assertEqual(self.drive("meter"), "true")
        self.assertFalse(self.calls.exists())
        self.wait_for(lambda: self.expect(40)["layout"]["islands"] == idle and self.drive("meter") == "false")
        self.drive("up")
        self.expect(45)
        self.wait_for(lambda: self.expect(45)["layout"]["islands"][1]["width"] == 240)
        self.wait_for(lambda: self.expect(45)["layout"]["islands"] == idle)
        self.drive("open")
        self.drive("midpoint")
        self.expect(50)
        self.assertEqual(self.drive("meter"), "false")
        self.drive("arrow")
        self.expect(55)
        self.assertEqual(self.drive("meter"), "false")
        self.ipc("togglePopup", "brightness").check_returncode()
        self.ipc("brightnessDown").check_returncode()
        self.expect(50)
        self.assertEqual(self.drive("meter"), "true")
        self.ipc("brightnessUp").check_returncode()
        self.expect(55)
        self.wait_for(lambda: self.expect(55)["layout"]["islands"] == idle)
        (self.home / "reject").touch()
        self.drive("down")
        self.assertEqual(self.expect(55, failed=True)["layout"]["islands"], idle)

    def test_display_drag_and_keyboard_levels_do_not_move_the_bar(self):
        self.launch("screen,backlight,40,40%,100\ndell::kbd_backlight,leds,1,50%,2\n",
                    "{show_label: true, popup: {width: 240}}")
        before = self.expect(40, 1)
        self.drive("open")
        self.drive("drag")
        self.expect(90, 1)
        self.drive("off")
        self.expect(90, 0)
        self.drive("high")
        self.expect(90, 2)
        self.drive("minimum")
        after = self.expect(1, 2)
        self.assertEqual(after["popup"], "brightness")
        self.assertEqual(before["layout"], after["layout"])
        self.assertEqual(self.calls.read_text().splitlines(), [
            "-c backlight -d screen set 90", "-c leds -d dell::kbd_backlight set 0",
            "-c leds -d dell::kbd_backlight set 2", "-c backlight -d screen set 1",
        ])

    def test_scroll_reads_current_hardware_and_respects_device_selection(self):
        other = "other,backlight,32,32%,100\ninput3::capslock,leds,1,100%,1\n"
        self.launch(other + "panel,backlight,140,70%,200\n")
        self.expect(70)
        self.set_devices(other + "panel,backlight,8,4%,200\n")
        self.drive("up")
        self.expect(5)
        self.drive("up")
        self.expect(10)
        self.set_devices(other)
        self.drive("down")
        self.expect(32)
        self.assertEqual(self.calls.read_text().splitlines(),
                         ["-c backlight -d panel set 10", "-c backlight -d panel set 20"])

    def test_panel_adjustments_read_each_light_before_stepping(self):
        self.launch("screen,backlight,40,40%,100\nkbd_backlight,leds,20,20%,100\n")
        self.expect(40, 20)
        self.set_devices("screen,backlight,50,50%,100\nkbd_backlight,leds,20,20%,100\n")
        self.drive("open")
        self.expect(50, 20)
        self.set_devices("screen,backlight,90,90%,100\nkbd_backlight,leds,20,20%,100\n")
        self.drive("arrow")
        self.expect(95, 20)
        self.set_devices("screen,backlight,95,95%,100\nkbd_backlight,leds,60,60%,100\n")
        self.drive("wheel")
        self.expect(95, 70)
        self.assertEqual(self.calls.read_text().splitlines(), [
            "-c backlight -d screen set 95", "-c leds -d kbd_backlight set 70",
        ])

    def test_reversing_at_either_limit_keeps_the_return_step(self):
        self.launch("screen,backlight,100,100%,100\n")
        self.expect(100)
        self.drive("reverse")
        self.expect(95)
        self.set_devices("screen,backlight,1,1%,100\n")
        self.drive("reverseLow")
        self.expect(2)

    def test_preset_selection_uses_the_written_level(self):
        self.launch("screen,backlight,8,53%,15\n")
        self.expect(53)
        self.drive("open")
        self.drive("25%")
        self.expect(27)
        self.assertEqual(self.calls.read_text().strip(), "-c backlight -d screen set 4")
        self.assertEqual(self.drive("selected"), "true")

    def test_clicking_selected_preset_restores_level_after_hardware_change(self):
        self.launch("screen,backlight,40,40%,100\n")
        self.expect(40)
        self.set_devices("screen,backlight,50,50%,100\n")
        self.drive("open")
        self.expect(50)
        self.set_devices("screen,backlight,90,90%,100\n")
        self.drive("50%")
        self.wait_for(self.calls.exists)
        self.expect(50)
        # A second click confirms the current level without writing it again.
        self.set_devices("screen,backlight,50,50%,100\nkbd_backlight,leds,1,50%,2\n")
        self.drive("50%")
        self.expect(50, 1)
        self.assertEqual(self.calls.read_text().splitlines(), ["-c backlight -d screen set 50"])

    def test_slider_midpoint_restores_level_after_hardware_change(self):
        self.launch("screen,backlight,40,40%,100\n")
        self.expect(40)
        self.set_devices("screen,backlight,50,50%,100\n")
        self.drive("open")
        self.expect(50)
        self.set_devices("screen,backlight,75,75%,100\n")
        self.drive("midpoint")
        self.wait_for(self.calls.exists)
        self.expect(50)
        self.assertEqual(self.calls.read_text().splitlines(), ["-c backlight -d screen set 50"])

    def test_coarse_display_has_one_button_per_level(self):
        self.launch("screen,backlight,2,50%,4\n")
        self.expect(50)
        self.drive("open")
        self.drive("25%")
        self.expect(25)
        self.assertEqual(json.loads(self.drive("presets")), [
            ["25%", True], ["50%", False], ["75%", False], ["100%", False],
        ])

    def test_removing_last_device_hides_widget_and_closes_panel(self):
        self.launch("screen,backlight,50,50%,100\n")
        self.expect(50)
        self.drive("open")
        self.assertEqual(self.expect(50)["popup"], "brightness")
        self.set_devices("")
        self.drive("refresh")
        state = self.expect(None)
        self.assertFalse(state["widgets"][0]["visible"])
        self.assertIsNone(state["popup"])

    def test_explicit_devices_never_fall_back_to_other_lights(self):
        other = "panel,backlight,10,10%,100\nother::kbd_backlight,leds,2,100%,2\n"
        self.launch(other + "screen,backlight,40,40%,100\ndell::kbd_backlight,leds,1,50%,2\n",
                    "{display_device: screen, keyboard_device: 'dell::kbd_backlight'}")
        self.expect(40, 1)
        self.set_devices(other)
        self.drive("up")
        state = self.expect(None)
        self.assertFalse(state["widgets"][0]["visible"])
        self.assertFalse(self.calls.exists())

    def test_read_failure_blocks_adjustment_until_a_fresh_sample(self):
        self.launch("screen,backlight,40,40%,100\n")
        self.expect(40)
        flag = self.home / "unreadable"
        flag.touch()
        self.drive("up")
        self.expect(None, failed=True)
        self.drive("up")
        flag.unlink()
        self.drive("refresh")
        self.expect(40)
        self.assertFalse(self.calls.exists())

    def test_failed_and_ignored_adjustments_preserve_confirmed_value(self):
        self.launch("screen,backlight,40,40%,100\n")
        self.expect(40)
        for failure in ("reject", "ignore"):
            flag = self.home / failure
            flag.touch()
            self.drive("up")
            self.expect(40, failed=True)
            flag.unlink()
            self.drive("drag")
            self.expect(90)
            self.set_devices("screen,backlight,40,40%,100\n")
            self.drive("refresh")
            self.expect(40)

    def test_external_changes_and_keyboard_only_fallback(self):
        self.launch("screen,backlight,50,50%,100\n")
        self.expect(50)
        self.drive("open")
        self.set_devices("screen,backlight,75,75%,100\n")
        self.expect(75)
        self.set_devices("kbd_backlight,leds,32,25%,128\n")
        self.drive("refresh")
        state = self.expect(None, 32)
        self.assertEqual(state["widgets"][0]["brightness"]["keyboardPercent"], 25)
        self.drive("up")
        self.drive("refresh")
        self.expect(None, 32)
        self.assertFalse(self.calls.exists())

    def test_scale_and_numeric_entry(self):
        self.launch("screen,backlight,50,50%,100\n", "{popup: {duration: 0}}")
        self.expect(50)
        self.drive("open")
        self.assertEqual(json.loads(self.drive("presets")), [
            ["Min", False], ["25%", False], ["50%", True], ["75%", False], ["Max", False],
        ])
        self.drive("Min")
        self.expect(1)
        self.drive("Max")
        self.expect(100)
        self.drive("editable")
        self.drive("type 37")
        self.expect(37)

    def test_fine_scroll_and_drag(self):
        self.launch("screen,backlight,40,40%,100\n")
        self.expect(40)
        self.drive("open")
        self.drive("fine")
        self.expect(41)
        self.drive("fine drag")
        self.expect(61)
        self.set_devices("screen,backlight,32,32%,100\n")
        self.drive("refresh")
        self.expect(32)

    def test_toggle_restores_keyboard_level(self):
        self.launch("screen,backlight,50,50%,100\nkbd_backlight,leds,1,33%,3\n")
        self.expect(50, 1)
        self.drive("open")
        self.drive("Turn keyboard light off")
        self.expect(50, 0)
        self.drive("Restore keyboard light")
        self.expect(50, 1)
        self.drive("High")
        self.expect(50, 3)

    def test_idle_delay_is_selectable_inline(self):
        self.launch("screen,backlight,50,50%,100\n", "{popup: {duration: 0}}")
        self.expect(50)
        self.drive("open")
        self.drive("Brightness automation")
        self.assertEqual(self.drive("delay arrows"), "ok")
        for label, minutes in [("1 min", 1), ("2 min", 2), ("5 min", 5), ("10 min", 10), ("Off", 0)]:
            self.drive(label)
            self.assertEqual(self.drive("delay"), str(minutes))
        self.assertEqual(self.drive("escape"), "Brightness automation")
        self.assertFalse(self.calls.exists())

    def levels(self, source, ac, battery, restore=-1):
        self.wait_for(lambda: json.loads(self.drive("levels")) == [source, ac, battery, restore])

    def test_edit_both_profiles_and_keep_learning(self):
        self.launch("screen,backlight,100,50%,200\n")
        self.expect(50)
        self.drive("remember")
        self.levels("ac", 100, -1)
        self.drive("open")
        self.drive("Brightness automation")
        self.drive("Edit Battery brightness")
        self.drive("type 101")
        self.levels("ac", 100, -1)
        self.drive("type 35")
        self.levels("ac", 100, 70)
        self.assertFalse(self.calls.exists())
        self.drive("Edit AC brightness")
        self.drive("type 85")
        self.expect(85)
        self.levels("ac", 170, 70)
        self.drive("battery")
        self.expect(35)
        self.drive("up")
        self.expect(40)
        self.levels("battery", 170, 80)
        self.drive("ac")
        self.expect(85)

    def test_failed_active_profile_edit_preserves_saved_level(self):
        self.launch("screen,backlight,50,50%,100\n")
        self.expect(50)
        self.drive("remember")
        self.levels("ac", 50, -1)
        self.drive("open")
        self.drive("Brightness automation")
        (self.home / "reject").touch()
        self.drive("Edit AC brightness")
        self.drive("type 80")
        self.expect(50, failed=True)
        self.levels("ac", 50, -1)

    def test_power_source_changes_during_idle_do_not_save_the_dim_level(self):
        self.launch("screen,backlight,80,80%,100\n")
        self.expect(80)
        self.drive("remember")
        self.levels("ac", 80, -1)
        self.drive("battery")
        self.levels("battery", 80, 80)
        self.drive("open")
        self.drive("25%")
        self.expect(25)
        self.drive("idle")
        self.expect(10)
        self.levels("battery", 80, 25, 25)
        self.drive("ac")
        self.levels("ac", 80, 25, 80)
        self.drive("wake")
        self.expect(80)
        self.drive("battery")
        self.expect(25)
        self.assertEqual([line.split()[-1] for line in self.calls.read_text().splitlines()],
                         ["25", "10", "80", "25"])

    def test_idle_never_brightens_a_dim_screen_or_overwrites_external_input(self):
        self.launch("screen,backlight,4,4%,100\n")
        self.expect(4)
        self.drive("idle")
        self.drive("remember")
        self.levels("ac", 4, -1)
        self.assertFalse(self.calls.exists())
        self.drive("wake")
        self.set_devices("screen,backlight,71,71%,100\n")
        self.drive("refresh")
        self.expect(71)
        self.drive("idle")
        self.expect(10)
        self.set_devices("screen,backlight,43,43%,100\n")
        self.drive("wake")
        self.expect(43)
        self.levels("ac", 43, -1)
        self.drive("idle")
        self.expect(10)
        self.drive("disable")
        self.expect(43)

    def test_wake_retries_an_unconfirmed_write(self):
        self.launch("screen,backlight,76,76%,100\n")
        self.expect(76)
        self.drive("idle")
        self.expect(10)
        ignored = self.home / "ignore"
        ignored.touch()
        self.drive("wake")
        self.expect(10, failed=True)
        self.levels("", -1, -1, 76)
        ignored.unlink()
        self.expect(76)
        self.levels("", -1, -1)

    def test_hardware_change_supersedes_failed_wake(self):
        self.launch("screen,backlight,72,72%,100\n")
        self.expect(72)
        self.drive("idle")
        self.expect(10)
        reject = self.home / "reject"
        reject.touch()
        self.drive("wake")
        self.expect(10, failed=True)
        self.set_devices("screen,backlight,43,43%,100\n")
        reject.unlink()
        self.expect(43)
        self.levels("", -1, -1)
        self.assertEqual(len(self.calls.read_text().splitlines()), 2)

    def test_idle_preserves_unconfirmed_power_profile(self):
        self.launch("screen,backlight,50,50%,100\n")
        self.expect(50)
        self.drive("remember")
        self.levels("ac", 50, -1)
        self.drive("open")
        self.drive("Brightness automation")
        self.drive("Edit Battery brightness")
        self.drive("type 35")
        reject = self.home / "reject"
        reject.touch()
        self.drive("battery")
        self.expect(50, failed=True)
        reject.unlink()
        self.drive("idle")
        self.expect(10)
        self.levels("battery", 50, 35, 35)
        self.drive("wake")
        self.expect(35)
        self.levels("battery", 50, 35)

    def test_power_change_recovers_after_retry_limit(self):
        self.launch("screen,backlight,50,50%,100\n")
        self.expect(50)
        self.drive("remember")
        self.levels("ac", 50, -1)
        self.drive("open")
        self.drive("Brightness automation")
        self.drive("Edit Battery brightness")
        self.drive("type 35")
        reject = self.home / "reject"
        reject.touch()
        self.drive("battery")
        self.wait_for(lambda: self.calls.exists() and len(self.calls.read_text().splitlines()) == 4)
        self.expect(50, failed=True)
        self.levels("battery", 50, 35)
        reject.unlink()
        self.drive("ac")
        self.levels("ac", 50, 35)
        self.expect(50)
        self.drive("battery")
        self.expect(35)

    def test_restart_during_idle_recovers_the_saved_display_level(self):
        self.launch("screen,backlight,72,72%,100\n")
        self.expect(72)
        self.drive("remember")
        self.levels("ac", 72, -1)
        self.drive("idle")
        self.expect(10)
        self.wait_for(lambda: any("restore=72" in f.read_text() for f in self.home.rglob("*brightness.ini")))
        self.host.terminate()
        self.host.wait(timeout=5)
        self.start_shell()
        self.expect(72)
        self.drive("ac")
        self.levels("ac", 72, -1)
        self.assertNotRegex((self.home / "test.log").read_text(), r"TypeError|ReferenceError|Binding loop")
