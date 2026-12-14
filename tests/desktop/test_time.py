"""Drive the clock widgets on a private display with a local notification sink."""

import json
import shutil
import subprocess
import time
from datetime import date, datetime, timedelta, timezone

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class TimeTest(SwayTest):
    def setUp(self):
        super().setUp()
        self.env.update(XDG_STATE_HOME=str(self.home / "state"), TZ="UTC",
                        PATH=f"{self.home}:{self.env['PATH']}", PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        notify = self.home / "notify-send"
        notify.write_text('#!/bin/sh\necho "$*" >> "$HOME/notices"\n')
        notify.chmod(0o755)
        self.layout = self.home / "pleat.yaml"
        self.layout.write_text("""
bar:
  clock:
    format: "HH:mm:ss"
    interactions: {left: "popup:calendar", middle: "popup:timer"}
islands:
  - position: center
    widgets: [bar.clock, timer, stopwatch, world-clock]
widgets:
  world-clock: {cities: [Asia/Tokyo]}
  calendar: {week_start: sunday, date_format: yyyy-MM-dd}
defaults: {popup: {duration: 0}}
""")
        self.shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = self.shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const [op, id, arg] = action.split(":")
                const widget = bar.findWidget(id)
                if (op === "openWithGrab") {
                    widget.click("left")
                    return panel.WlrLayershell.keyboardFocus === WlrKeyboardFocus.OnDemand ? "on-demand" : "other"
                }
                if (op === "click") { widget.click(arg ?? "left"); return "ok" }
                if (op === "bar") return widget.provider.suffix
                if (op === "clipboard") return Quickshell.clipboardText
                if (op === "popup") return popup.opened ? popup.owner.spec.id + "@" + popup.anchor.spec.id : ""
                function find(item, match) {
                    if (!item?.visible) return null
                    if (match(item)) return item
                    for (const child of item.children) {
                        const hit = find(child, match)
                        if (hit) return hit
                    }
                }
                const page = popup.owner?.page.item
                if (op === "right") {
                    const item = widget ?? find(page, control => control.acceptedButtons === Qt.RightButton)
                    keys.mouseClick(item, item.width / 2, item.height / 2, Qt.RightButton)
                    return "ok"
                }
                if (op === "text") return find(page, item => item.text === id) ? "yes" : "no"
                if (op === "day") {
                    const grid = find(page, item => item.browse)
                    if (id) keys.keyClick(id === "next" ? Qt.Key_Right : Qt.Key_Home)
                    return Qt.formatDate(grid.selected, "yyyy-MM-dd") + "," + grid.offset
                }
                if (op === "field") {
                    const field = find(page, item => item.unit === id)
                    const input = find(field, item => item.selectAll)
                    input.forceActiveFocus()
                    input.selectAll()
                    for (const digit of arg) keys.keyClick(digit)
                    keys.keyClick(Qt.Key_Return)
                    return "ok"
                }
                if (op === "navigate") {
                    const list = find(page, item => item instanceof ListView)
                    const outer = find(page, item => item.panelScroll)
                    if (id === "hover") {
                        if (arg) keys.mouseMove(list, Number(arg), 90)
                        return find(list, item => item instanceof DeviceRow && item.hovered) ? "yes" : "no"
                    }
                    if (id === "wheel") {
                        keys.mouseWheel(list, 40, 40, 0, -960, Qt.NoButton)
                        return "ok"
                    }
                    const steps = Number(id)
                    for (let i = 0; i < Math.abs(steps); ++i)
                        keys.keyClick(steps > 0 ? Qt.Key_Down : Qt.Key_Up)
                    const row = list.currentItem
                    const y = row.mapToItem(list, 0, 0).y
                    return JSON.stringify([list.currentIndex, outer.contentY,
                                           row.activeFocus && y >= 0 && y + row.height <= list.height])
                }
                if (op === "search") {
                    const input = find(page, item => item.hint?.startsWith("Search cities") && item.input).input
                    input.text = id
                    input.accepted()
                    return "ok"
                }
                const button = find(page, item => item.label === action && item.activated)
                if (!button?.enabled) return "missing"
                button.activated()
                return "ok"
            }
        """))
        self.launch()

    def launch(self):
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(self.layout))
        self.host = self.start("qs", "-n", "-p", self.shell)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

    def ipc(self, *args):
        return subprocess.run(["qs", "ipc", "--pid", str(self.host.pid), "call", "pleat", *args],
                              env=self.env, capture_output=True, text=True, timeout=3)

    def drive(self, action):
        result = self.ipc("drive", action)
        self.assertEqual(result.returncode, 0, result.stderr + (self.home / "test.log").read_text())
        value = result.stdout.strip()
        self.assertNotEqual(value, "missing", action + (self.home / "test.log").read_text())
        return value

    def restart(self):
        self.host.terminate()
        self.host.wait(5)
        self.launch()

    def tearDown(self):
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign")

    def test_clock_format_and_time_zone(self):
        self.layout.write_text("""
islands: []
bar:
  clock:
    format: "HH:mm:ss"
    date_format: yyyy-MM-dd
    popup: {duration: 0}
""")
        self.restart()
        self.drive("right:bar.clock")
        self.assertRegex(self.drive("bar:bar.clock"), r"^\d{1,2}:\d\d:\d\d [AP]M$")
        self.assertEqual(self.drive("popup"), "")
        self.drive("click:bar.clock")
        self.wait_for(lambda: self.drive("text:Time zone") == "yes")
        self.assertEqual(self.drive("text:Copy time"), "no")
        self.assertEqual(self.drive("text:Copy date"), "no")
        self.drive("Time zone")
        self.drive("search:Kathmandu")

        def matches(minutes, pattern):
            value = self.drive("bar:bar.clock")
            instant = datetime.now(timezone.utc) + timedelta(minutes=minutes)
            return any(value == (instant - timedelta(seconds=i)).strftime(pattern).lstrip(" ")
                       for i in (0, 1))

        self.wait_for(lambda: matches(345, "%l:%M:%S %p"))
        self.env["TZ"] = "Africa/Johannesburg"
        self.restart()
        self.wait_for(lambda: matches(345, "%l:%M:%S %p"))
        self.drive("click:bar.clock")
        self.wait_for(lambda: self.drive("text:Kathmandu") == "yes")
        day = datetime.now(timezone.utc) + timedelta(minutes=345)
        self.assertEqual(self.drive("text:" + day.date().isoformat()), "yes")
        self.drive("right")
        self.wait_for(lambda: matches(345, "%H:%M:%S"))
        self.drive("Time zone")
        self.drive("search:Automatic")
        self.wait_for(lambda: matches(120, "%H:%M:%S"))
        self.assertEqual(self.drive("text:Automatic · SAST"), "yes")
        self.drive("Time zone")
        self.drive("search:UTC")
        self.wait_for(lambda: matches(0, "%H:%M:%S"))

    def test_time_zone_search_stays_in_place_during_rapid_keyboard_navigation(self):
        self.drive("click:bar.clock")
        self.drive("Time zone")
        self.wait_for(lambda: self.drive("text:Abidjan") == "yes")
        self.assertEqual(self.drive("navigate:hover:40"), "yes")
        # The first Down moves focus from the search field to Automatic.
        for steps, index in [(1, 0), (35, 35), (-22, 13), (-13, 0), (7, 7), (-7, 0)]:
            with self.subTest(steps=steps):
                self.assertEqual(json.loads(self.drive(f"navigate:{steps}")), [index, 0, True])
                self.assertEqual(self.drive("navigate:hover"), "no")
        self.assertEqual(self.drive("navigate:hover:43"), "yes")
        self.drive("navigate:wheel")
        self.wait_for(lambda: json.loads(self.drive("navigate:0")) == [0, 0, False])
        self.assertEqual(json.loads(self.drive("navigate:-1")), [0, 0, True])

    def test_clock_shortcut_keeps_custom_format_and_calendar_in_sync(self):
        self.layout.write_text(self.layout.read_text().replace("HH:mm:ss", "ddd 'at' h:mm ap"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.assertRegex(self.drive("bar:bar.clock"), r"^\w+ at \d{1,2}:\d\d [ap]m$")
        self.drive("click:bar.clock")
        self.drive("right:bar.clock")
        self.assertRegex(self.drive("bar:bar.clock"), r"^\w+ at \d\d:\d\d$")
        self.drive("Time zone")
        self.drive("search:Kiritimati")

        def local_time():
            return datetime.now(timezone.utc) + timedelta(hours=14)

        self.wait_for(lambda: self.drive("bar:bar.clock") == local_time().strftime("%a at %H:%M"))
        self.assertEqual(self.drive("day").split(",")[0], local_time().date().isoformat())
        self.assertEqual(self.drive("text:" + local_time().date().isoformat()), "yes")
        self.assertEqual(self.drive("text:Copy time"), "no")
        self.drive("right:bar.clock")
        self.assertRegex(self.drive("bar:bar.clock"), r"^\w+ at \d{1,2}:\d\d [ap]m$")

    def test_standalone_calendar_follows_the_selection(self):
        self.layout.write_text("islands: [{widgets: [calendar]}]\ndefaults: {popup: {duration: 0}}")
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("click:calendar")
        today = self.drive("day")
        self.assertEqual(self.drive("text:Today"), "no")
        self.assertEqual(self.drive("text:Copy time"), "no")
        self.assertEqual(self.drive("text:Time zone"), "no")
        selected = date.fromisoformat(self.drive("day:next").split(",")[0])
        self.assertEqual(selected, date.fromisoformat(today.split(",")[0]) + timedelta(days=1))
        heading = selected.strftime("%A, %-d %B")
        self.assertEqual(self.drive("text:" + heading), "yes")
        self.assertEqual(self.drive("text:Today"), "yes")
        self.drive("Copy date")
        self.assertEqual(self.drive("clipboard"), heading + " " + str(selected.year))
        self.assertEqual(self.drive("text:Copied"), "yes")
        self.drive("Today")
        self.assertEqual(self.drive("day"), today)
        self.assertEqual(self.drive("text:Today"), "no")
        self.assertEqual(self.drive("text:Copy date"), "yes")
        self.drive("click:calendar")
        self.drive("click:calendar")
        self.assertNotEqual(self.drive("day:next"), today)

    def test_calendar_does_not_request_exclusive_focus_with_hyprland_grab(self):
        # Exercise the Hyprland focus policy on Sway before a keyboard enter event.
        self.env["HYPRLAND_INSTANCE_SIGNATURE"] = "test"
        self.restart()
        self.assertEqual(self.drive("openWithGrab:bar.clock"), "on-demand")

    def test_calendar_and_timer_share_the_clock_trigger(self):
        self.assertRegex(self.drive("bar:bar.clock"), r"^\d\d:\d\d:\d\d$")
        self.drive("click:bar.clock")
        self.assertEqual(self.drive("popup"), "calendar@bar.clock")
        day = self.drive("day")
        selected, offset = day.split(",")
        self.assertEqual(int(offset), date.fromisoformat(selected).replace(day=1).isoweekday() % 7)
        self.assertNotEqual(self.drive("day:next"), day)
        self.assertEqual(self.drive("day:home"), day)
        self.drive("Next month")
        self.assertNotEqual(self.drive("day"), day)
        self.drive("Today")
        self.assertEqual(self.drive("day"), day)
        self.drive("click:bar.clock:middle")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.drive("5m")
        self.drive("Start")
        self.assertEqual(self.drive("bar:timer"), "05:00")
        self.drive("Pause")
        self.drive("+1 min")
        self.drive("click:timer")
        self.assertEqual(self.drive("popup"), "timer@timer")
        self.assertEqual(self.drive("bar:timer"), "06:00")
        self.drive("Cancel")
        self.assertEqual(self.drive("bar:timer"), "")

    def test_move_calendar_into_the_bar_without_replacing_its_open_panel(self):
        self.drive("click:bar.clock")
        self.drive("Next month")
        selected = self.drive("day")
        self.layout.write_text(self.layout.read_text().replace("[bar.clock,", "[calendar, bar.clock,"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.assertEqual(self.drive("popup"), "calendar@bar.clock")
        self.assertEqual(self.drive("day"), selected)
        self.drive("Copy date")
        self.assertEqual(self.drive("clipboard"), selected.split(",")[0])

    def test_timer_finishes_once_after_restart(self):
        self.drive("click:timer")
        self.drive("field:min:0")
        self.drive("field:sec:2")
        self.drive("Start")
        self.drive("click:timer")
        self.restart()
        notices = self.home / "notices"
        self.wait_for(notices.exists)
        self.restart()
        self.assertEqual(self.drive("bar:timer"), "")
        self.assertEqual(notices.read_text().count("Timer finished"), 1)

    def test_stopwatch_laps_and_pause_survive_restart(self):
        self.drive("click:stopwatch")
        self.drive("Start")
        time.sleep(0.1)
        self.drive("Lap")
        self.drive("Pause")
        self.restart()
        self.drive("click:stopwatch")
        self.assertEqual(self.drive("text:Lap 1"), "yes")
        self.drive("Resume")
        self.drive("Lap")
        self.drive("Pause")
        self.assertEqual(self.drive("text:Lap 2"), "yes")
        self.drive("Reset")
        self.assertEqual(self.drive("bar:stopwatch"), "")

    def test_world_clock_city_search_and_removal(self):
        self.drive("click:world-clock")
        self.assertEqual(self.drive("text:Tokyo"), "yes")
        self.drive("+ Add city")
        self.drive("search:Kathmandu")
        self.wait_for(lambda: self.drive("text:Kathmandu") == "yes")
        self.drive("Remove Tokyo")
        self.restart()
        self.drive("click:world-clock")
        self.assertEqual(self.drive("text:Tokyo"), "no")
        self.assertEqual(self.drive("text:Kathmandu"), "yes")
        self.wait_for(lambda: self.drive("text:5h 45m ahead") == "yes"
                      or self.drive("text:Tomorrow · 5h 45m ahead") == "yes")
