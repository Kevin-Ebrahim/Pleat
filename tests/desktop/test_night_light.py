"""Exercise the Night Light schedule with a private display, clock and temperature."""

import json
import os
import shutil
import subprocess

from .pleat_cli import DEFAULTS, ROOT, snapshot
from .sway import SwayTest


class NightLightTest(SwayTest):
    def setUp(self):
        super().setUp()
        self.shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(DEFAULTS / "pleat.yaml"))
        self.env["XDG_STATE_HOME"] = str(self.home / "state")
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        (self.home / "temperature").write_text("6500")
        for name, body in {
            "omarchy": """
t=$(cat "$HOME/temperature")
if [ "$3" = --status ]; then
    if [ "$t" = null ]; then echo '{"enabled":false,"temperature":null}'; exit; fi
    if [ "$t" -lt 6000 ]; then on=true; else on=false; fi
    printf '{"enabled":%s,"temperature":%s}' "$on" "$t"
else
    echo toggle >> "$HOME/calls"
    if [ -p "$HOME/wake" ]; then
        setsid timeout 4 sh -c 'cat "$HOME/wake" >/dev/null; echo updated; echo ready >&2; touch "$HOME/alive"' &
    fi
    if [ -f "$HOME/reject-once" ]; then mv "$HOME/reject-once" "$HOME/rejected"; exit 1; fi
    [ -f "$HOME/reject" ] && exit 1
    if [ -f "$HOME/reject-four" ] && [ "$(wc -l < "$HOME/calls")" -le 4 ]; then exit 1; fi
    if [ "$t" != null ] && [ "$t" -lt 6000 ]; then echo 6500; else echo 4000; fi > "$HOME/temperature"
    if [ -f "$HOME/lost-reply" ]; then exit 1; fi
fi
""",
            "hyprctl": """
echo "$3" >> "$HOME/calls"
if [ -p "$HOME/wake" ]; then
    echo update > "$HOME/wake"
    unlink "$HOME/wake"
fi
if [ -f "$HOME/disconnect" ]; then
    code=$(cat "$HOME/disconnect")
    unlink "$HOME/disconnect"
    echo null > "$HOME/temperature"
    [ "$code" = invalid ] && { echo "Invalid temperature"; exit 0; }
    exit "$code"
fi
echo "$3" > "$HOME/temperature"
echo ok
""",
        }.items():
            command = self.home / name
            command.write_text("#!/bin/sh\n" + body)
            command.chmod(0o755)

    def run_light(self, start, *steps):
        (self.shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell

ShellRoot {
    NightLightState {
        id: light
        property var changes: []
        onStatusFeedback: (label, value) => changes.push([label, value])
        spec: LiveConfig.config.widgets.find(w => w.id === "night-light")
        now: new Date(2026, 11, 14, 0, """ + str(start) + """)
    }
    Window {
        visible: true
        width: 322; height: 450
        TestCase { id: keys; when: false }
        Loader {
            id: panel
            width: 280
            sourceComponent: light.panel
            Keys.onEscapePressed: event => event.accepted = item.handleEscape()
        }
    }
    function at(minute) { light.now = new Date(2026, 11, 14, 0, minute) }
    function report() {
        console.log("RESULT", JSON.stringify([panel.item.status, light.adjustmentValue, light.prefs.daily]))
    }
    Timer {
        property int index: 0
        property var actions: [
""" + ",\n".join("() => { " + step + " }" for step in steps) + """
        ]
        interval: 120; running: true; repeat: true
        onTriggered: {
            if (light.busy || light.probe.running) return
            if (index >= actions.length) Qt.quit()
            else if (actions[index]() !== false) ++index
        }
    }
}
""")
        result = subprocess.run(["qs", "-n", "-p", self.shell], env=self.env, text=True,
                                capture_output=True, timeout=7)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign")
        return [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]

    def test_service_can_log_after_the_toggle_has_exited(self):
        # Omarchy starts Hyprsunset in the background. Wake it on the next adjustment.
        os.mkfifo(self.home / "wake")
        self.run_light(600, "light.trigger()", "light.setValue(3200)", "report()")
        self.wait_for((self.home / "alive").exists)

    def test_disconnect_stops_stale_writes_and_next_toggle_recovers(self):
        (self.home / "temperature").write_text("3700")
        (self.home / "disconnect").write_text("3")
        self.assertEqual(self.run_light(600,
            "light.setValue(3200)",
            "report(); light.setValue(3000); light.adjust(1)",
            "light.trigger()", "report()",
        ), [["Off", 3700, False], ["On", 3700, False]])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["3200", "toggle", "3700"])

    def test_only_acknowledged_temperature_writes_release_the_next_target(self):
        for reply in ("ok", "3", "5", "0", "invalid"):
            with self.subTest(reply=reply):
                (self.home / "temperature").write_text("3700")
                (self.home / "calls").write_text("")
                if reply != "ok":
                    (self.home / "disconnect").write_text(reply)
                result = self.run_light(600, """
                    light.writingChanged.connect(() => {
                        if (light.writing && light.writes.sent === 3200) light.setValue(3100)
                    })
                    light.setValue(3200)
                """, "report()")
                self.assertEqual((self.home / "calls").read_text().splitlines(),
                                 ["3200", "3100"] if reply == "ok" else ["3200"])
                self.assertEqual(result, [["On", 3100, False]] if reply == "ok" else [["Off", 3700, False]])

    def test_only_confirmed_state_changes_show_feedback(self):
        (self.home / "temperature").write_text("3600")
        self.assertEqual(self.run_light(1199,
            "light.setValue(3300)", "light.trigger()", "light.schedule(true, 1200, 420)",
            "at(1200)", "light.refresh()", "at(1440 + 420)",
            'console.log("RESULT", JSON.stringify(light.changes))',
        ), [[["Night Light", "Off"], ["Night Light", "On"], ["Night Light", "Off"]]])

    def test_schedule_opens_on_click_and_escape_restores_focus(self):
        setup = """
            const button = panel.item.children.find(c => c.Accessible.name === "Schedule")
            function sample() {
                console.log("RESULT", JSON.stringify([button.Accessible.expanded,
                    button.activeFocus, panel.item.implicitHeight > button.y + button.height]))
            }
        """
        readings = self.run_light(1200, setup + """
            keys.mouseClick(button)
            sample()
        """, setup + """
            sample()
            keys.keyClick(Qt.Key_Escape)
            sample()
            keys.keyClick(Qt.Key_Space)
            sample()
            keys.keyClick(Qt.Key_Escape)
            sample()
        """)
        self.assertEqual(readings, [[True, False, False], [True, False, True], [False, True, False],
                                    [True, True, True], [False, True, False]])

    def test_overnight_schedule_and_manual_override_survive_restart(self):
        self.assertEqual(self.run_light(1199,
            "report(); light.schedule(true, 1200, 420)",
            "report(); at(1200)",
            "report(); light.setValue(3300)",
            "report(); light.trigger()",
            "report()",
        ), [["Off", 4000, False], ["Off until 20:00", 4000, True],
            ["On until 07:00", 4000, True], ["On until 07:00", 3300, True], ["Off until 20:00", 3300, True]])
        self.assertEqual(self.run_light(1300,
            "report(); at(1440)",
            "report(); at(1440 + 420)",
            "report(); at(1440 + 1200)",
            "report(); at(2880 + 420)",
            "report()",
        ), [["Off until 20:00", 3300, True]] * 3 + [["On until 07:00", 3300, True], ["Off until 20:00", 3300, True]])
        self.assertEqual((self.home / "calls").read_text().splitlines(),
                         ["toggle", "3300", "toggle", "toggle", "3300", "toggle"])

    def test_switch_and_pause_preview_before_the_service_responds(self):
        self.assertEqual(self.run_light(600, """
            const row = panel.item.children.find(i => i instanceof RadioToggle)
            const mark = row.children.find(i => i instanceof SwitchMark)
            keys.mouseClick(mark)
            console.log("RESULT", JSON.stringify([row.label, mark.displayedChecked, light.active]))
        """, """
            const row = panel.item.children.find(i => i instanceof RadioToggle)
            const mark = row.children.find(i => i instanceof SwitchMark)
            panel.item.children.find(i => i instanceof PanelSelector).activated(0)
            console.log("RESULT", JSON.stringify([row.label, mark.displayedChecked, light.active, light.paused]))
        """, "report()"), [["On", True, False], ["Paused until 10:30", False, True, False],
                          ["Paused until 10:30", 4000, False]])

    def test_pause_and_resume_without_daily_schedule(self):
        (self.home / "temperature").write_text("3600")
        self.assertEqual(self.run_light(1430,
            "light.pause(30)", "report(); at(1459)", "report(); at(1460)",
            "report(); light.pause(60)", "report(); light.trigger()", "report()",
        ), [["Paused until 00:20", 3600, False]] * 2 + [
            ["On", 3600, False], ["Paused until 01:20", 3600, False], ["On", 3600, False]])

    def test_pausing_near_end_cannot_turn_light_back_on_after_schedule(self):
        self.assertEqual(self.run_light(590,
            "light.schedule(true, 480, 600)", "report(); light.pause(60)",
            "report(); at(600)", "report(); at(650)", "report()",
        ), [["On until 10:00", 4000, True], ["Paused until 10:00", 4000, True],
            ["Off until 08:00", 4000, True], ["Off until 08:00", 4000, True]])

    def test_disabled_schedule_keeps_the_setting_and_scroll_starts_at_remembered_temperature(self):
        self.assertEqual(self.run_light(1330,
            "light.schedule(true, 1200, 420)", "light.setValue(3500)",
            "light.schedule(false, 1200, 420)", "at(1440 + 420)",
            "report(); light.trigger()", "report(); light.adjust(1)", "report()",
        ), [["On", 3500, False], ["Off", 3500, False], ["On", 3400, False]])

    def test_expired_pause_resumes_on_startup(self):
        (self.home / "temperature").write_text("3100")
        self.assertEqual(self.run_light(600, "light.pause(60)", "report()"),
                         [["Paused until 11:00", 3100, False]])
        self.assertEqual(self.run_light(670, "report()"), [["On", 3100, False]])

    def test_failed_toggle_does_not_claim_a_pause(self):
        (self.home / "temperature").write_text("3700")
        (self.home / "reject").touch()
        self.assertEqual(self.run_light(600, "light.pause(30)", "report(); light.refresh()",
            'report(); console.log("RESULT", JSON.stringify(light.changes))',
        ), [["Unavailable", 3700, False], ["On", 3700, False], []])

    def test_scheduled_start_recovers_from_a_rejected_toggle(self):
        (self.home / "reject-once").touch()
        self.assertEqual(self.run_light(1199, "light.schedule(true, 1200, 420)", "at(1200)",
            "if (!light.active || light.failed) return false; report()"), [["On until 07:00", 4000, True]])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["toggle", "toggle"])

    def test_new_schedule_edge_supersedes_a_failed_start(self):
        (self.home / "reject-once").touch()
        self.assertEqual(self.run_light(1199, "light.schedule(true, 1200, 420)", "at(1200)",
            "at(1440 + 420)", "light.refresh()", "report()"), [["Off until 20:00", 4000, True]])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["toggle"])

    def test_next_evening_gets_fresh_retries_after_sleep(self):
        (self.home / "reject-four").touch()
        self.assertEqual(self.run_light(1250,
            "light.schedule(true, 1200, 420)",
            "if (light.failures < 4) return false; light.refresh()",
            "report(); at(1440 + 1250)",
            "if (!light.active) return false; report()",
        ), [["Off until 20:00", 4000, True], ["On until 07:00", 4000, True]])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["toggle"] * 5)

    def test_expired_pause_retries_until_confirmed(self):
        (self.home / "temperature").write_text("3700")
        self.run_light(600, "light.pause(30)")
        (self.home / "reject-once").touch()
        self.assertEqual(self.run_light(630, "if (!light.active || light.failed) return false; report()"), [["On", 3700, False]])

    def test_lost_reply_does_not_toggle_twice(self):
        (self.home / "lost-reply").touch()
        self.assertEqual(self.run_light(1199, "light.schedule(true, 1200, 420)", "at(1200)",
            "if (!light.active || light.failed) return false; report()"), [["On until 07:00", 4000, True]])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["toggle"])
