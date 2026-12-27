"""Drive the clock widgets on a private display with a local notification sink."""

import json
import os
import shutil
import struct
import subprocess
import time
import wave
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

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
                const popup = panel.popup
                const [op, id, arg] = action.split(":")
                const widget = bar.findWidget(id)
                if (op === "expire") {
                    const timer = widget.provider
                    timer.start()
                    timer.deadline = Date.now() - 1
                    return "ok"
                }
                if (op === "refresh") { widget.provider.refresh(); return "ok" }
                if (op === "island") return find(bar, item => item.text === id) ? "yes" : "no"
                if (op === "probe") {
                    const provider = widget?.provider
                    if (!provider) return "loading"
                    if (provider.failed) return "failed"
                    if (provider.active) return provider.activityText
                    return provider.data.enabled === false ? "off" : "loading"
                }
                if (op === "completion") return find(bar, item => item.text === id + " finished") ? "yes" : "no"
                if (op === "activity") {
                    const clock = bar.findWidget("bar.clock")
                    if (id === "hover") {
                        const badge = find(bar, item => item instanceof ActivityBadge)
                        const target = arg === "edge" ? find(bar, item => item instanceof BarClock)
                            : arg === "badge" ? badge : clock.clockLabel
                        const x = arg === "edge" ? target.width + target.padding - Style.pillInset - 1 : target.width / 2
                        keys.mouseMove(target, x, target.height / 2)
                        return badge?.containsMouse && clock.paint.background !== Style.line ? "badge"
                            : !badge?.containsMouse && clock.paint.background === Style.line ? "clock" : "none"
                    }
                    if (id === "digit") {
                        keys.mouseClick(clock.clockLabel, arg === "last" ? clock.clockLabel.width - 3 : 3, clock.clockLabel.height / 2)
                        return "ok"
                    }
                    if (id === "hold" || id === "release") {
                        const hit = find(bar, item => item instanceof ActivityEnd && item.leading).keyTarget
                        if (id === "hold") keys.mousePress(hit, 12, hit.height / 2, Qt.MiddleButton)
                        else keys.mouseRelease(hit, 12, hit.height / 2, Qt.MiddleButton)
                        return String(hit.pressed)
                    }
                    if (id === "masked") {
                        // QtTest delivers clicks even outside the compositor's input mask.
                        const badge = find(bar, item => item instanceof ActivityBadge)
                        if (!badge) return "false"
                        const point = badge.mapToItem(null, badge.width / 2, badge.height / 2)
                        function covers(region) {
                            return (region.x <= point.x && point.x < region.x + region.width
                                && region.y <= point.y && point.y < region.y + region.height)
                                || region.regions.some(covers)
                        }
                        return String(covers(panel.mask))
                    }
                    if (id === "clear" || id === "feedbackClear") {
                        const island = find(bar, item => item instanceof BarClock)
                        if (island.feedback.showing !== (id === "feedbackClear")) return "false"
                        const reading = island.feedback.showing ? island.feedback.meter : clock.clockLabel
                        const start = reading.mapToItem(island, 0, 0).x
                        const badges = island.children.filter(item => item.visible && item instanceof ActivityBadge)
                        const ends = island.children.filter(item => item.visible && item instanceof ActivityEnd)
                        if (!island.feedback.showing && !ends.length && badges.length === 1) {
                            const badge = badges[0]
                            if (start - badge.x - badge.width < Style.pillLabelGap
                                || Math.abs(badge.x - (island.width - start - reading.width)) > 1) return "false"
                        }
                        return String(badges.length === Number(arg) && badges.every(badge =>
                            (badge.leading ? badge.x + badge.width <= start : badge.x >= start + reading.width)
                            && ends.every(end => end.x + end.width <= badge.x || badge.x + badge.width <= end.x)))
                    }
                    if (id === "badge") {
                        const badge = find(bar, item => item instanceof ActivityBadge
                            && item.leading === (arg !== "right") && item.lower === (arg === "lower"))
                        if (!badge) return "missing"
                        keys.mouseClick(badge)
                        return "ok"
                    }
                    if (id === "ready") {
                        const end = find(bar, item => item instanceof ActivityEnd && item.leading)
                        return end?.keyTarget.enabled && end.clock.compact === end.clock.target ? "yes" : "no"
                    }
                    if (arg === "enter") {
                        const hit = find(bar, item => item.parent?.shortcut && item.activeFocusOnTab && item.enabled)
                        if (!hit) return "missing"
                        hit.forceActiveFocus()
                        keys.keyClick(Qt.Key_Return)
                        return "ok"
                    }
                    keys.mouseClick(clock, id === "right" ? clock.width + 14 : -14, clock.height / 2)
                    return "ok"
                }
                if (op === "openWithGrab") {
                    widget.click("left")
                    return panel.WlrLayershell.keyboardFocus === WlrKeyboardFocus.OnDemand ? "on-demand" : "other"
                }
                if (op === "switchLeft") {
                    keys.mouseClick(panel.contentItem, Number(id), Style.top + Style.diameter / 2)
                    if (!side.moving) return "no switch"
                    let left = side.x
                    for (let i = 0; i < 80 && side.moving; ++i) {
                        keys.wait(5)
                        if (side.x > left + 0.01) return "overshot"
                        left = side.x
                    }
                    return side.moving ? "unfinished" : "settled"
                }
                if (op === "pointerOpen") {
                    keys.mouseClick(widget)
                    if (arg === "escape") keys.keyClick(Qt.Key_Escape)
                    return "ok"
                }
                if (op === "click") { widget.click(arg ?? "left"); return "ok" }
                if (op === "elapsed") {
                    widget.provider.base = Number(arg) * 1000
                    return "ok"
                }
                if (op === "widgetWidth") return String(widget.width)
                if (op === "islandWidth") return String(find(bar, item => item instanceof BarClock).width)
                if (op === "width") return String(popup.width)
                if (op === "height") return String(popup.height)
                if (op === "bar") return widget.provider.suffix
                if (op === "zone") { widget.provider.setZone(arg); return "ok" }
                if (op === "savedZone") return widget.provider.zone
                if (op === "minute") { widget.provider.reading.instant = new Date(Number(arg) * 60000); return "ok" }
                if (op === "tick") { TimeZones.minute = Number(id); return "ok" }
                if (op === "zones") return TimeZones.loading ? "loading" : TimeZones.loadFailed ? "failed" : "ready"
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
                const page = popup.currentPage?.item
                if (op === "popupDuration") return String(popup.options.duration)
                if (op === "session") return RecordingFeed.reading?.session ?? ""
                if (op === "stopPress" || op === "stopRelease") {
                    const button = id === "panel" ? find(page, item => item instanceof PanelButton && item.label === "Stop recording")
                        : find(bar, item => item instanceof ActivityEnd && !item.leading)?.keyTarget
                    if (!button?.enabled) return "missing"
                    if (op === "stopPress") keys.mousePress(button)
                    else keys.mouseRelease(button)
                    return String(button.pressed)
                }
                if (op === "chooseActivity" || op === "activityReady") {
                    const row = find(page, item => item.choose && item.label === id)
                    if (op === "activityReady") return String(!!row?.enabled && popup.viewport.enabled)
                    if (!row?.enabled) return "missing"
                    keys.mouseClick(row)
                    return "ok"
                }
                if (op === "wave") {
                    const wave = find(id === "panel" ? page : bar, item => item instanceof MicrophoneWave)
                    if (!wave) return "0"
                    const bars = wave.children.filter(item => item instanceof Rectangle)
                    const heights = bars.map(item => Math.round(item.mapToItem(wave, 0, item.height).y
                        - item.mapToItem(wave, 0, 0).y))
                    if (arg === "shape") return JSON.stringify(heights)
                    if (arg === "lit") return String(bars.filter(item => item.opacity > 0.5).length)
                    return String(Math.max(0, ...heights))
                }
                if (op === "timerProgress" || op === "timerColor") {
                    const track = find(page, item => item instanceof ProgressTrack)
                    if (op === "timerColor" && track) {
                        if (Qt.colorEqual(track.fillColor, track.parent.tones.muted)) return "paused"
                        return Qt.colorEqual(track.fillColor, track.parent.tones.accent) ? "normal" : "warm"
                    }
                    return track ? String(track.fraction) : "missing"
                }
                if (op === "dateAction") {
                    const copy = find(page, i => i instanceof CopyButton && i.subject === "date")
                    const zone = find(bar, i => i.label === "Time zone" && i.activated)
                    if (id === "escape") { keys.keyClick(Qt.Key_Escape); return "ok" }
                    if (id === "zone") { keys.mouseClick(zone); return "ok" }
                    if (id === "focused") return String(!!zone?.activeFocus)
                    if (!copy) return "missing"
                    if (id === "hover") keys.mouseMove(copy, 14, copy.height / 2)
                    if (id === "click") keys.mouseClick(copy, 14, copy.height / 2)
                    if (id === "key") { copy.forceActiveFocus(); keys.keyClick(Qt.Key_Return) }
                    const icon = find(copy, i => i instanceof Glyph)
                    return JSON.stringify([copy.label, icon.opacity, copy.width])
                }
                if (op === "switch") {
                    const toggle = find(page, item => item instanceof SwitchMark)
                    if (!toggle) return "loading"
                    if (id === "click") keys.mouseClick(toggle)
                    return JSON.stringify([toggle.displayedChecked, toggle.checked, toggle.busy])
                }
                if (op === "right") {
                    const item = widget ?? find(page, control => control.acceptedButtons === Qt.RightButton)
                    keys.mouseClick(item, item.width / 2, item.height / 2, Qt.RightButton)
                    return "ok"
                }
                if (op === "order") {
                    const left = find(page, item => item instanceof PanelButton && item.label === id)
                    const right = find(page, item => item instanceof PanelButton && item.label === arg)
                    return String(left?.x < right?.x)
                }
                if (op === "fastest") {
                    bar.findWidget("stopwatch").provider.laps = [12110, 23100, 34560]
                    const best = find(page, item => item.text === "00:10.99")
                    return String(best?.font.bold && !Qt.colorEqual(best.color, Style.ink))
                }
                if (op === "stopwatch") {
                    const watch = bar.findWidget("stopwatch").provider
                    const digits = find(page, i => typeof i.text === "string" && /^[0-9:]+[.][0-9]{2}$/.test(i.text))
                    return JSON.stringify([digits.text, watch.read(), watch.laps])
                }
                if (op === "text") return find(page, item => item.text === action.slice(5)) ? "yes" : "no"
                if (op === "world") {
                    const clock = find(page, item => item.world && item.order)
                    if (id === "pins") {
                        const globe = find(page, item => item.project && item.points)
                        globe.turn(0, Number(arg), false)
                        return globe.points.map(p => p.id).join(",")
                    }
                    if (id === "centered") {
                        const globe = find(page, item => item.project && item.points)
                        const point = globe.points.find(p => p.id === globe.selected)
                        return String(!!point && Math.hypot(point.x, point.y) < 1)
                    }
                    if (id === "order") return clock.order.join(",")
                    if (id === "preview") return String(clock.preview)
                    if (id === "homeDetail") return find(page, item => item.index === 0 && item.focusTime).detail
                    if (id === "view") {
                        if (popup.fold < 1) return "opening"
                        if (arg) {
                            const button = find(page, item => item.label === arg && item.activated)
                            keys.mouseClick(button, button.width / 2, button.height / 2)
                        }
                        const disk = find(page, item => item instanceof Canvas)
                        return !disk ? "list" : disk.scale === 1 ? "globe" : "moving"
                    }
                    if (id === "right") keys.keyClick(Qt.Key_Right, arg ? Qt.ShiftModifier : Qt.NoModifier)
                    if (id === "focusBack") {
                        const back = find(page, item => item instanceof PanelBackButton)
                        back.forceActiveFocus()
                        return String(back.activeFocus)
                    }
                    if (id === "escape") keys.keyClick(Qt.Key_Escape)
                    if (id === "drag" || id === "scrub") {
                        const row = find(page, item => item.name === arg && item.focusTime)
                        const track = id === "scrub"
                        const x = row.width / 2, y = track ? 58 : 10
                        const endX = track ? 7 + (row.width - 14) / 4 : x
                        const endY = track ? y : y - row.height
                        keys.mousePress(row, x, y)
                        keys.mouseMove(row, endX, endY)
                        keys.mouseRelease(row, endX, y)
                    }
                    if (id === "rotate" || id === "pin" || id === "hover") {
                        const globe = find(page, item => item.project && item.points)
                        const disk = find(globe, item => item instanceof Canvas)
                        if (id !== "rotate") {
                            const pin = globe.points.find(p => p.id === arg)
                            if (id === "hover") {
                                keys.mouseMove(disk, 40, 40)
                                keys.mouseMove(disk, disk.width / 2 + pin.x, disk.height / 2 + pin.y)
                                return globe.hovered
                            }
                            keys.mouseClick(disk, disk.width / 2 + pin.x, disk.height / 2 + pin.y)
                            return globe.selected
                        }
                        const before = globe.longitude
                        keys.mousePress(disk, 100, 100)
                        keys.mouseMove(disk, 160, 110)
                        keys.mouseRelease(disk, 160, 110)
                        return String(globe.longitude - before)
                    }
                    return "ok"
                }
                if (op === "dateRing") {
                    const grid = page.Window.activeFocusItem
                    const cell = grid.children.find(item => item.selected)
                    if (id === "hover") {
                        const other = grid.children.find(item => item.day && item.day.getMonth() === cell.day.getMonth() && !item.selected && !item.current)
                        keys.mouseMove(other, 5, 5)
                    }
                    if (id === "fill") {
                        const hovered = grid.children.find(item => item.containsMouse && !item.selected)
                        return String(!!hovered && find(hovered, item => item instanceof PressFace).children[0].color.a > 0)
                    }
                    if (id === "click") keys.mouseClick(cell)
                    return String(find(cell, item => item instanceof PressFace).children[0].border.width)
                }
                if (op === "day") {
                    const grid = find(page, item => item.browse)
                    if (id === "wheel") {
                        for (let i = 0; i < 6; ++i)
                            keys.mouseWheel(grid, grid.width / 2, grid.height / 2, 0, -20, Qt.NoButton)
                    } else if (id) keys.keyClick(id === "next" ? Qt.Key_Right : Qt.Key_Home)
                    return Qt.formatDate(grid.selected, "yyyy-MM-dd") + "," + grid.offset
                }
                if (op === "field") {
                    const field = find(page, item => item.unit === id)
                    const input = find(field, item => item.selectAll)
                    input.forceActiveFocus()
                    if (arg === undefined) return input.text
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
                if (op === "search" || op === "filter") {
                    const picker = find(page, item => item instanceof TimeZonePicker)
                    const input = picker.searchField.input
                    if (action.includes(":")) input.text = action.slice(7)
                    if (op === "filter") return picker.results.join(",")
                    input.accepted()
                    return "ok"
                }
                const button = find(page, item => item.label === action && item.activated)
                if (!button?.enabled) return "missing"
                button.activated(false)
                return "ok"
            }
        """))
        self.launch()

    def launch(self):
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(self.layout, self.env))
        self.host = self.start("qs", "-n", "-p", self.shell)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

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

    def test_clock_settings_follow_widget_ids_across_shells(self):
        state = self.home / "custom #state?%20"
        self.env["XDG_STATE_HOME"] = str(state)
        self.layout.write_text("islands: [{widgets: [bar.clock, clock]}]")
        self.restart()
        self.drive("zone:bar.clock:Asia/Tokyo")
        self.drive("zone:clock:UTC")
        for widget, zone in [("bar.clock", "Asia/Tokyo"), ("clock", "UTC")]:
            saved = (state / "pleat/clock" / f"{widget}.ini").read_text()
            self.assertIn(zone, saved)
            self.assertNotIn("spec=", saved)

        self.shell = shutil.copytree(self.shell, self.home / "checkout")
        self.restart()
        self.assertEqual(self.drive("savedZone:bar.clock"), "Asia/Tokyo")
        self.assertEqual(self.drive("savedZone:clock"), "UTC")
        self.env["XDG_STATE_HOME"] = str(self.home / "independent")
        self.restart()
        self.assertEqual(self.drive("savedZone:bar.clock"), "")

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

    def mock_zones(self):
        self.jump = int(datetime(2026, 3, 8, 7, tzinfo=timezone.utc).timestamp() / 60)
        self.calls = self.home / "calls"
        self.calls.touch()
        self.catalog = self.home / "catalog"
        self.rules = json.dumps({"local": "UTC", "cities": {
            "UTC": {"rules": [[0, 0]]}, "Asia/Tokyo": {"rules": [[0, 540]]},
            "America/New_York": {"rules": [[0, -300], [self.jump, -240]]},
        }})
        executable = self.home / "catalog-helper"
        executable.write_text("""#!/bin/sh
if [ "$1" != world-zones ]; then exec "$REAL_PLEAT" "$@"; fi
echo catalog >> "$HOME/calls"
cat "$HOME/catalog" || exit 1
if [ -f "$HOME/hold" ]; then
    touch "$HOME/started"
    while [ -f "$HOME/hold" ]; do sleep .05; done
fi
""")
        executable.chmod(0o755)
        fallback = self.home / "date"
        fallback.write_text("""#!/bin/sh
echo "$TZ" >> "$HOME/calls"
[ -f "$HOME/fail-date" ] && exit 1
exec /usr/bin/date "$@"
""")
        fallback.chmod(0o755)
        self.env.update(PLEAT_EXECUTABLE=str(executable), REAL_PLEAT=str(ROOT / "pleat"))
        self.layout.write_text(self.layout.read_text().replace("bar.clock, timer", "bar.clock, clock, timer"))
        self.restart()
        self.drive(f"tick:{self.jump - 1}")

    def test_clocks_share_rules_across_daylight_saving_and_world_clock(self):
        self.mock_zones()
        self.catalog.write_text(self.rules)
        self.drive("zone:clock:UTC")
        self.drive(f"minute:bar.clock:{self.jump - 1}")
        self.drive(f"minute:clock:{self.jump - 1}")
        self.assertEqual(self.drive("bar:clock"), "06:59")
        self.assertEqual(self.calls.read_text(), "")
        self.drive("zone:bar.clock:America/New_York")
        self.drive("zone:clock:Asia/Tokyo")
        self.wait_for(lambda: self.drive("bar:bar.clock") == "01:59:00")
        self.assertEqual(self.drive("bar:clock"), "15:59")
        self.drive(f"minute:bar.clock:{self.jump}")
        self.assertEqual(self.drive("bar:bar.clock"), "03:00:00")
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "UTC,Asia/Tokyo")
        self.assertEqual(self.calls.read_text().splitlines(), ["catalog"])

        midnight = (self.jump // 1440 + 1) * 1440
        self.drive(f"tick:{midnight - 1}")
        self.wait_for(lambda: self.drive("zones") == "ready")
        self.drive(f"tick:{midnight}")
        self.wait_for(lambda: self.drive("zones") == "ready")
        self.drive(f"tick:{midnight + 1}")
        self.assertEqual(self.calls.read_text().splitlines(), ["catalog"] * 3)

    def test_named_clock_recovers_from_fallback_and_keeps_valid_rules(self):
        self.mock_zones()
        self.drive(f"minute:bar.clock:{self.jump - 1}")
        self.drive("zone:bar.clock:America/New_York")
        self.wait_for(lambda: self.drive("bar:bar.clock") == "01:59:00")
        self.assertEqual(self.calls.read_text().splitlines(), ["catalog", "America/New_York"])
        (self.home / "fail-date").touch()
        self.drive(f"minute:bar.clock:{self.jump}")
        self.wait_for(lambda: self.drive("bar:bar.clock") == "—")
        self.drive("click:bar.clock")
        self.catalog.write_text(self.rules)
        self.drive(f"tick:{self.jump}")
        self.wait_for(lambda: self.drive("bar:bar.clock") == "03:00:00")
        today = date.fromisoformat(self.drive("day").split(",")[0])
        tomorrow = date.fromisoformat(self.drive("day:next").split(",")[0])
        self.assertEqual(tomorrow, today + timedelta(days=1))
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.catalog.write_text("broken")
        self.drive(f"tick:{self.jump + 60}")
        self.wait_for(lambda: self.drive("zones") == "failed")
        self.drive(f"minute:bar.clock:{self.jump + 1}")
        self.assertEqual(self.drive("bar:bar.clock"), "03:01:00")
        self.assertEqual(self.calls.read_text().splitlines()[-2:], ["catalog", "catalog"])
        self.drive(f"tick:{self.jump + 3 * 1440}")
        self.wait_for(lambda: self.drive("text:Time zones unavailable") == "yes")
        self.wait_for(lambda: self.drive("bar:bar.clock") == "—")

    def test_world_clock_tracks_atomic_system_zone_change(self):
        directory = self.home / "etc"
        directory.mkdir()
        link = directory / "localtime"
        link.symlink_to("/usr/share/zoneinfo/UTC")
        source = self.shell / "widgets/time/TimeZones.qml"
        source.write_text(source.read_text().replace("/etc/localtime", str(link)))
        self.mock_zones()
        self.catalog.write_text(self.rules)
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "UTC,Asia/Tokyo")
        self.catalog.write_text(json.dumps(dict(json.loads(self.rules), local="Asia/Tokyo")))
        replacement = self.home / "next-zone"
        replacement.symlink_to("/usr/share/zoneinfo/Asia/Tokyo")
        replacement.replace(link)
        self.wait_for(lambda: self.drive("world:order") == "Asia/Tokyo")

    def test_wake_during_lookup_requests_one_fresh_catalog(self):
        self.mock_zones()
        self.catalog.write_text(self.rules)
        hold = self.home / "hold"
        hold.touch()
        try:
            self.drive("click:world-clock")
            self.wait_for(lambda: (self.home / "started").exists())
            self.catalog.write_text(json.dumps(dict(json.loads(self.rules), local="Asia/Tokyo")))
            self.drive(f"tick:{self.jump + 120}")
            self.drive(f"tick:{self.jump + 240}")
        finally:
            hold.unlink()
        self.wait_for(lambda: self.drive("world:order") == "Asia/Tokyo")
        self.assertEqual(self.calls.read_text().splitlines(), ["catalog", "catalog"])

    def test_failed_catalog_only_retries_while_in_use(self):
        self.mock_zones()
        self.drive("zone:bar.clock:Asia/Tokyo")
        self.wait_for(lambda: self.drive("bar:bar.clock") != "—")
        self.drive("zone:bar.clock:UTC")
        self.drive(f"tick:{self.jump}")
        self.assertEqual(self.drive("zones"), "failed")
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Time zones unavailable") == "yes")
        self.drive("click:world-clock")
        self.wait_for(lambda: not self.drive("popup"))
        self.drive(f"tick:{self.jump + 1}")
        self.drive(f"tick:{self.jump + 2}")
        self.assertEqual(self.drive("zones"), "failed")
        self.catalog.write_text(self.rules)
        self.drive("zone:bar.clock:Asia/Tokyo")
        self.wait_for(lambda: self.drive("zones") == "ready")
        self.assertEqual(self.calls.read_text().splitlines().count("catalog"), 3)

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

        # Kiritimati crosses from one hour digit to two at 20:00 UTC.
        minute = int(datetime(2026, 1, 1, 20, tzinfo=timezone.utc).timestamp() // 60)
        self.drive(f"minute:bar.clock:{minute - 1}")
        width = self.drive("widgetWidth:bar.clock")
        self.drive(f"minute:bar.clock:{minute}")
        self.assertEqual(self.drive("widgetWidth:bar.clock"), width)

    def test_island_date_reveals_copy_and_opens_time_zones_from_header(self):
        self.layout.write_text(self.layout.read_text().replace(
            "widgets: [bar.clock, timer, stopwatch, world-clock]",
            "widgets: [bar.clock]\n    dynamic: {activities: [timer]}").replace("duration: 0", "duration: 285"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("pointerOpen:bar.clock:escape")
        self.assertEqual(self.drive("popup"), "")
        self.drive("click:bar.clock")
        day = self.drive("day")
        label, opacity, width = json.loads(self.drive("dateAction"))
        self.assertEqual((label, opacity), ("Copy date", 0))
        self.drive("dateAction:hover")
        self.wait_for(lambda: json.loads(self.drive("dateAction")) == ["Copy date", 1, width])
        self.assertEqual(json.loads(self.drive("dateAction:click")), ["Copied", 1, width])
        self.assertEqual(self.drive("clipboard"), day.split(",")[0])
        selected = self.drive("day:next")
        self.assertNotEqual(selected, day)
        self.assertEqual(json.loads(self.drive("dateAction:key"))[0], "Copied")
        self.assertEqual(self.drive("clipboard"), selected.split(",")[0])
        self.drive("Today")
        self.assertEqual(self.drive("day"), day)
        self.drive("dateAction:zone")
        self.assertEqual(self.drive("text:Time zone"), "yes")
        self.drive("dateAction:escape")
        self.assertEqual(self.drive("dateAction:focused"), "true")

        self.drive("click:bar.clock")
        self.layout.write_text(Path(__file__).with_name("popup_stress.yaml").read_text())
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.drive("click:bar.clock")
        selected = date.fromisoformat(self.drive("day").split(",")[0])
        self.assertEqual(self.drive("text:" + selected.strftime("%-d %b %Y")), "yes")
        self.drive("dateAction:click")
        self.assertEqual(self.drive("clipboard"), selected.strftime("%A, %-d %B %Y"))

    def test_standalone_calendar_follows_the_selection(self):
        self.layout.write_text("islands: [{widgets: [calendar]}]\ndefaults: {popup: {duration: 0}}")
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("pointerOpen:calendar")
        today = self.drive("day")
        self.assertEqual(self.drive("dateRing"), "0")
        self.assertEqual(self.drive("text:Today"), "no")
        self.assertEqual(self.drive("text:Copy time"), "no")
        self.assertEqual(self.drive("text:Time zone"), "no")
        selected = date.fromisoformat(self.drive("day:next").split(",")[0])
        self.assertEqual(selected, date.fromisoformat(today.split(",")[0]) + timedelta(days=1))
        self.assertEqual(self.drive("dateRing:hover"), "1.5")
        self.wait_for(lambda: self.drive("dateRing:fill") == "true")
        self.assertEqual(self.drive("dateRing"), "1.5")
        self.drive("day:home")
        self.assertEqual(self.drive("dateRing:fill"), "false")
        self.drive("day:next")
        self.assertEqual(self.drive("dateRing:click"), "0")
        heading = selected.strftime("%A, %-d %B")
        self.assertEqual(self.drive("text:" + heading), "yes")
        self.assertEqual(self.drive("text:Today"), "yes")
        label, opacity, width = json.loads(self.drive("dateAction"))
        self.assertEqual((label, opacity), ("Copy date", 0))
        self.drive("dateAction:hover")
        self.wait_for(lambda: json.loads(self.drive("dateAction")) == ["Copy date", 1, width])
        self.assertEqual(json.loads(self.drive("dateAction:click")), ["Copied", 1, width])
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
        next_month = self.drive("day")
        self.assertNotEqual(next_month, day)
        self.drive("Today")
        self.assertEqual(self.drive("day:wheel"), next_month)
        self.drive("Today")
        self.assertEqual(self.drive("day"), day)
        self.drive("click:bar.clock:middle")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.assertEqual(self.drive("field:min"), "25")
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

    def test_activities_keep_the_first_running_widget_until_it_ends(self):
        layout = """
reduced_motion: true
defaults: {popup: {duration: 0}}
bar:
  clock:
    interactions: {middle: "popup:timer", right: "popup:stopwatch"}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer, stopwatch]}
"""
        self.layout.write_text(layout)

        def slots():
            return json.loads(self.ipc("status").stdout).get("activities")

        self.wait_for(slots)
        self.assertIsNone(slots()["left"]["current"])
        self.drive("elapsed:stopwatch:3599")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        width = self.drive("islandWidth")
        self.drive("elapsed:stopwatch:3600")
        self.wait_for(lambda: self.drive("bar:stopwatch") == "01:00:00")
        self.assertEqual(self.drive("islandWidth"), width)
        self.drive("elapsed:stopwatch:0")
        self.drive("click:bar.clock:right")
        self.drive("Start")
        self.drive("click:bar.clock:middle")
        self.drive("Start")
        self.drive("Pause")
        self.assertEqual(slots()["left"]["current"], "stopwatch")
        self.assertEqual(slots()["right"]["current"], "timer")
        self.assertIsNone(slots()["shortcut"])
        self.layout.write_text(layout.replace("[timer, stopwatch]", "[stopwatch, timer]"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.assertEqual(slots()["left"]["current"], "stopwatch")
        self.drive("activity:left")
        self.assertEqual(self.drive("popup"), "stopwatch@bar.clock")
        self.drive("Pause")
        self.drive("Reset")
        self.assertEqual(slots()["left"], {"current": "stopwatch", "active": []})
        self.drive("activity:left")
        self.wait_for(lambda: slots()["left"]["current"] == "timer")
        self.assertEqual(slots()["shortcut"], "Resume timer")
        self.drive("activity:right")
        self.assertEqual(self.drive("popup"), "")
        self.assertEqual(slots()["shortcut"], "Pause timer")
        self.drive("activity:right:enter")
        self.assertEqual(slots()["shortcut"], "Resume timer")
        self.assertEqual(self.drive("popup"), "")
        remaining = self.drive("bar:timer")
        self.drive("activity:left")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.assertEqual(self.drive("bar:timer"), remaining)
        self.drive("+1 min")
        self.assertEqual(self.drive("bar:timer"), f"{int(remaining[:2]) + 1:02}{remaining[2:]}")
        self.drive("Cancel")
        self.drive("activity:left")
        self.wait_for(lambda: slots()["left"]["current"] is None)
        self.assertIsNone(slots()["shortcut"])

    def test_compact_clock_preserves_digit_clicks_and_centre_neighbours(self):
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
bar: {clock: {padding: 0, interactions: {left: "popup:calendar"}}}
islands:
  - {position: center, widgets: [timer]}
  - position: center
    padding: 0
    background: transparent
    widgets: [bar.clock]
    dynamic: {activities: [timer]}
  - {position: center, widgets: [calendar]}
""")

        def layout():
            return json.loads(self.ipc("status").stdout)["layout"]["islands"]

        self.wait_for(lambda: json.loads(self.ipc("status").stdout).get("activities"))
        idle = layout()
        self.wait_for(lambda: self.drive("activity:hover:edge") == "clock")
        self.drive("activity:digit")
        self.wait_for(lambda: self.drive("popup") == "calendar@bar.clock")
        self.assertEqual(layout(), idle)
        self.drive("activity:digit")
        self.drive("click:timer")
        self.drive("Start")
        self.drive("click:timer")
        self.wait_for(lambda: self.drive("activity:clear:1") == "true")
        self.assertEqual(layout()[-2:], idle[-2:])
        self.wait_for(lambda: self.drive("activity:hover") == "clock")
        self.wait_for(lambda: self.drive("activity:hover:badge") == "badge")
        self.assertEqual(self.drive("activity:masked"), "true")
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 mode 230x720"], env=self.env, check=True)
        self.wait_for(lambda: layout()[-1]["x"] < 230)
        self.assertEqual(self.drive("activity:clear:1"), "true")
        self.assertEqual(self.drive("activity:masked"), "true")
        self.drive("activity:digit:last")
        self.wait_for(lambda: self.drive("popup") == "calendar@bar.clock")

    def test_clock_pushes_only_center_neighbors_for_an_open_panel(self):
        source = """
defaults: {popup: {duration: 0}}
widgets: {timer: {popup: {duration: 285}}}
bar: {clock: {interactions: {left: "popup:calendar"}}}
islands:
  - {position: left, widgets: [bar.workspaces]}
  - {position: center, widgets: [world-clock]}
  - {position: center, widgets: [timer]}
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [stopwatch], neighbors: push}
  - {position: center, widgets: [calendar]}
"""

        def layout():
            return json.loads(self.ipc("status").stdout)["layout"]["islands"]

        self.layout.write_text(source.replace("neighbors: push", "neighbors: fixed"))
        self.wait_for(lambda: len(layout()) == 5)
        idle = layout()
        self.drive("activity:digit")
        self.assertEqual(self.drive("popup"), "calendar@bar.clock")
        self.assertEqual(layout(), idle)
        self.drive("activity:digit")

        self.layout.write_text(source)
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.drive("elapsed:stopwatch:75")
        self.wait_for(lambda: self.drive("activity:clear:1") == "true")
        self.assertEqual(layout(), idle)

        self.drive("activity:digit")
        opened = layout()
        self.assertEqual(opened[0], idle[0])
        growth = (opened[3]["width"] - idle[3]["width"]) / 2
        self.assertGreater(growth, 0)
        for i in (1, 2, 3, 4):
            self.assertAlmostEqual(opened[i]["x"], idle[i]["x"] + (growth if i == 4 else -growth))
        # Click the painted neighbor. It must travel back with its popup anchor.
        center = opened[2]["x"] + opened[2]["width"] / 2
        self.assertEqual(self.drive(f"switchLeft:{center}"), "settled")
        self.assertEqual(self.drive("popup"), "timer@timer")
        self.assertEqual(layout(), idle)
        self.drive("click:timer")

        # The resting bar still fits here, but a joined panel would cover a widget.
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 mode 410x720"], env=self.env, check=True)
        self.wait_for(lambda: layout()[-1]["x"] < 410)
        narrow = layout()
        self.drive("activity:digit")
        self.assertEqual(self.drive("popup"), "calendar@bar.clock")
        self.assertEqual(layout(), narrow)

    def start_pipewire(self):
        self.env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(self.home / "bus")
        self.start("dbus-daemon", "--session", "--nofork", "--address=" + self.env["DBUS_SESSION_BUS_ADDRESS"])
        self.start("pipewire")
        self.wait_for(lambda: (self.home / "pipewire-0").is_socket() and (self.home / "bus").is_socket())
        # Policy only. No hardware discovery or access to the host's audio session.
        self.start("wireplumber", "-p", "policy")

    def test_camera_follows_video_links_and_keeps_a_third_capture_visible(self):
        self.start_pipewire()
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
islands:
  - {position: left, widgets: [timer]}
  - position: center
    padding: 24
    widgets: [bar.clock]
    dynamic: {activities: [recording, microphone, camera], feedback: [audio], feedback_ms: 5000}
  - {position: right, widgets: [audio]}
""")

        def activities():
            return json.loads(self.ipc("status").stdout).get("activities")

        def link(source, target):
            self.wait_for(lambda: all(name + ":" in subprocess.check_output(
                ["pw-link", "-io"], env=self.env, text=True) for name in (source, target)))
            subprocess.run(["pw-link", source, target], env=self.env, check=True)

        caps = "video/x-raw,format=RGB,width=320,height=240"
        for source, metadata in (("Screen", "media.role=Screen"), ("Lens", "device.api=v4l2")):
            self.start("gst-launch-1.0", "videotestsrc", "is-live=true", "!", caps, "!", "pipewiresink",
                       "mode=provide", f"stream-properties=props,media.class=Video/Source,node.name={source},{metadata}")
        for name in ("Share", "Discord", "Firefox"):
            self.start("gst-launch-1.0", "pipewiresrc",
                       f"stream-properties=props,node.name={name},application.name={name},node.autoconnect=false",
                       "!", caps, "!", "fakesink")
        self.wait_for(activities)
        link("Screen", "Share")
        self.assertIsNone(activities()["left"]["current"])
        link("Lens", "Discord")
        self.wait_for(lambda: activities()["left"]["current"] == "camera")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:In use by Discord") == "yes")
        link("Lens", "Firefox")
        self.wait_for(lambda: self.drive("text:In use by Discord, Firefox") == "yes")
        subprocess.run(["pw-link", "-d", "Lens", "Discord"], env=self.env, check=True)
        self.wait_for(lambda: self.drive("text:In use by Firefox") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("popup") == "")

        recorder = self.start(shutil.copy("/usr/bin/sleep", self.home / "wf-recorder"), "60")
        (self.home / "omarchy-screenrecord-pid").write_text(str(recorder.pid))
        self.wait_for(lambda: activities()["right"]["current"] == "recording")
        self.start("pw-loopback", "-c", "2", "-i", "media.class=Audio/Sink node.name=Feed",
                   "-o", "media.class=Audio/Source node.name=TestMic")
        self.wait_for(lambda: "TestMic" in subprocess.check_output(["pw-link", "-o"], env=self.env, text=True))
        self.start("pw-cat", "-r", "--target", "TestMic", "--raw", "/dev/null")
        self.wait_for(lambda: activities()["waiting"] == ["microphone"])
        self.assertEqual(self.drive("activity:clear:1"), "true")
        deadline = str(int(time.time() * 1000) + 5000)
        self.assertEqual(self.ipc("showOsd", "microphone-muted", "0", deadline).stdout.strip(), "shown")
        self.wait_for(lambda: self.drive("activity:feedbackClear:3") == "true")
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 mode 230x720"], env=self.env, check=True)
        self.wait_for(lambda: self.drive("activity:clear:3") == "true")
        self.drive("activity:badge:lower")
        self.wait_for(lambda: self.drive("popup") == "camera@bar.clock")
        subprocess.run(["pw-link", "-d", "Lens", "Firefox"], env=self.env, check=True)
        self.wait_for(lambda: self.drive("popup") == "")
        self.assertNotIn("camera", str(activities()))

    def test_held_unmute_does_not_follow_a_replacement_microphone(self):
        self.start_pipewire()
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
islands:
  - {position: center, widgets: [bar.clock], dynamic: {activities: [microphone]}}
""")
        for name in ("Alpha", "Beta"):
            self.start("pw-loopback", "-c", "2", "-i", f"media.class=Audio/Sink node.name=Feed{name}",
                       "-o", f"media.class=Audio/Source node.name={name}")

        def shortcut():
            return (json.loads(self.ipc("status").stdout).get("activities") or {}).get("shortcut")

        def inputs():
            nodes = json.loads(subprocess.check_output(["pw-dump"], env=self.env))
            ids = [str(node["id"]) for node in nodes if node["type"] == "PipeWire:Interface:Node"
                   and node["info"]["props"].get("node.name") in ("Alpha", "Beta")]
            return ids if len(ids) == 2 else None

        ids = self.wait_for(inputs)
        for node in ids:
            subprocess.run(["wpctl", "set-mute", node, "1"], env=self.env, check=True)
        first = self.start("pw-cat", "-r", "--target", "Alpha", "--raw", "/dev/null")
        self.wait_for(lambda: shortcut() == "Unmute microphone")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        self.assertEqual(self.drive("activity:hold"), "true")
        self.start("pw-cat", "-r", "--target", "Beta", "--raw", "/dev/null")
        self.wait_for(lambda: shortcut() == "Manage microphones")
        first.terminate()
        self.wait_for(lambda: shortcut() == "Unmute microphone")
        self.assertEqual(self.drive("activity:release"), "false")
        self.assertEqual(shortcut(), "Unmute microphone")
        for node in ids:
            self.assertIn("MUTED", subprocess.check_output(["wpctl", "get-volume", node], env=self.env, text=True))

    def test_microphone_wave_follows_capture_and_does_not_monitor_itself(self):
        self.start_pipewire()
        self.start("pw-loopback", "-c", "2", "-i", "media.class=Audio/Sink node.name=Feed",
                   "-o", "media.class=Audio/Source node.name=TestMic node.description=Studio audio.position=[ AUX0 AUX1 ]")
        self.layout.write_text("""
islands:
  - {position: left, widgets: [timer]}
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [microphone]}
""")

        def activities():
            return json.loads(self.ipc("status").stdout).get("activities")

        def listen(name, channels=2):
            proc = subprocess.Popen(["pw-cat", "-r", "--target", "TestMic", "--properties",
                                     "application.name=" + name, "--channels", str(channels), "--raw", "-"], env=self.env,
                                    stdout=subprocess.DEVNULL, stderr=self.log)
            self.addCleanup(proc.wait, 5)
            self.addCleanup(proc.terminate)
            return proc

        def tone(amplitude):
            path = self.home / "tone.wav"
            with wave.open(str(path), "wb") as wav:
                wav.setparams((2, 2, 48000, 0, "NONE", ""))
                period = struct.pack("<hhhh", amplitude, amplitude, -amplitude, -amplitude)
                wav.writeframes(period * (24000 * 10))
            return self.start("pw-play", "--target", "Feed", path)

        self.wait_for(activities)
        self.wait_for(lambda: "TestMic" in subprocess.check_output(["pw-link", "-o"], env=self.env, text=True))
        self.assertIsNone(activities()["left"]["current"])
        mono = listen("Mono", 1)
        self.wait_for(lambda: activities()["shortcut"] == "Mute microphone")
        self.wait_for(lambda: self.drive("island:N/A") == "yes")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:Level unavailable") == "yes")
        self.drive("activity:left")
        first = listen("Discord")
        signal = tone(16000)
        self.wait_for(lambda: int(self.drive("wave")) >= 17)
        self.assertNotIn("missing channels present in capture stream", (self.home / "test.log").read_text())
        mono.terminate()
        signal.terminate()
        signal.wait(timeout=3)
        self.wait_for(lambda: self.drive("wave") == "2")
        self.assertEqual(self.drive("island:Mute"), "yes")
        soft = tone(30)
        self.wait_for(lambda: 10 <= int(self.drive("wave")) < 15)
        soft.terminate()
        soft.wait(timeout=3)
        self.wait_for(lambda: self.drive("wave") == "2")
        loud = tone(18000)
        self.wait_for(lambda: int(self.drive("wave")) >= 17)
        shape = json.loads(self.drive("wave:bar:shape"))
        self.assertEqual(shape, shape[::-1])
        self.assertGreater(shape[3], shape[0])
        loud.terminate()
        loud.wait(timeout=3)
        self.wait_for(lambda: self.drive("wave") == "2")
        tone(30)
        self.wait_for(lambda: int(self.drive("wave")) >= 10)
        self.drive("activity:right")
        self.wait_for(lambda: activities()["shortcut"] == "Unmute microphone")
        self.assertEqual(self.drive("island:Unmute"), "yes")
        self.wait_for(lambda: self.drive("wave") == "2")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:Discord · Muted") == "yes")
        self.drive("Unmute microphone")
        self.wait_for(lambda: int(self.drive("wave:panel")) > 25)
        second = listen("Firefox")
        self.wait_for(lambda: self.drive("text:Discord, Firefox · Live") == "yes")
        first.terminate()
        self.wait_for(lambda: self.drive("text:Firefox · Live") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        self.layout.write_text("reduced_motion: true\n" + self.layout.read_text())
        self.wait_for(lambda: self.drive("wave:bar:shape") == "[5,9,14,18,14,9,5]")
        self.wait_for(lambda: int(self.drive("wave:bar:lit")) > 0)
        self.drive("activity:right")
        self.wait_for(lambda: self.drive("wave:bar:lit") == "0")
        self.assertEqual(self.drive("wave:bar:shape"), "[5,9,14,18,14,9,5]")
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 mode 230x720"], env=self.env, check=True)
        self.wait_for(lambda: self.drive("wave") == "0")
        self.drive("activity:badge")
        self.wait_for(lambda: self.drive("popup") == "microphone@bar.clock")
        second.terminate()
        self.wait_for(lambda: activities()["left"]["current"] is None)
        self.assertEqual(self.drive("popup"), "")

    def test_recording_follows_omarchy_and_stops_only_on_confirmation(self):
        helper = self.home / "omarchy-capture-screenrecording"
        helper.write_text("""#!/bin/sh
echo "$*" >> "$HOME/requests"
test -f "$HOME/allow-stop" || exit 1
rm "$XDG_RUNTIME_DIR/omarchy-screenrecord-pid"
""")
        helper.chmod(0o755)
        marker = self.home / "omarchy-screenrecord-pid"
        marker.write_text(str(self.host.pid))
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
islands:
  - {position: left, widgets: [timer]}
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer, stopwatch, recording]}
  - {position: right, widgets: [stopwatch]}
""")

        def activities():
            return json.loads(self.ipc("status").stdout).get("activities")

        def islands():
            return [item for item in json.loads(self.ipc("status").stdout)["layout"]["islands"]
                    if "bar.workspaces" not in item["widgets"]]

        self.wait_for(activities)
        idle = islands()
        self.assertIsNone(activities()["left"]["current"])
        recorder = self.start(shutil.copy("/usr/bin/sleep", self.home / "wf-recorder"), "60")
        marker.write_text(str(recorder.pid))
        started = time.time() - 163
        os.utime(marker, (started, started))
        self.wait_for(lambda: activities()["shortcut"] == "Stop recording")
        self.assertEqual(activities()["left"]["current"], "recording")
        left, clock, right = islands()
        self.assertGreater(clock["width"], idle[1]["width"])
        self.assertLess(left["x"] + left["width"], clock["x"])
        self.assertLess(clock["x"] + clock["width"], right["x"])
        reading = self.drive("probe:recording")
        self.assertRegex(reading, r"^02:4[3-9]$")
        self.wait_for(lambda: self.drive("probe:recording") != reading)

        def replace_during_press(control):
            self.assertEqual(self.drive("stopPress:" + control), "true")
            replacement = self.start(self.home / "wf-recorder", "60")
            tmp = self.home / "replacement"
            tmp.write_text(str(replacement.pid))
            tmp.replace(marker)
            self.wait_for(lambda: self.drive("session").startswith(str(replacement.pid) + "-"))
            self.assertEqual(self.drive("stopRelease:" + control), "false")
            return replacement

        replace_during_press("shortcut")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:Screen recording") == "yes")
        recorder = replace_during_press("panel")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("popup") == "")
        self.assertFalse((self.home / "requests").exists())
        self.drive("activity:right")
        self.wait_for(lambda: (self.home / "requests").exists())
        self.assertEqual(self.drive("popup"), "")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:Could not stop recording") == "yes")
        (self.home / "allow-stop").touch()
        self.drive("Stop recording")
        self.wait_for(lambda: activities()["left"]["current"] is None)
        self.assertEqual(self.drive("popup"), "")
        self.assertEqual((self.home / "requests").read_text().splitlines(), ["--stop-recording"] * 2)
        self.wait_for(lambda: islands() == idle)

        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 mode 230x720"], env=self.env, check=True)
        self.wait_for(lambda: islands()[1]["x"] < 120)
        for widget in ("timer", "stopwatch"):
            self.drive("click:" + widget)
            self.drive("Start")
            self.drive("click:" + widget)
        self.drive("activity:badge")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.drive("activity:badge:right")
        self.assertEqual(self.drive("popup"), "stopwatch@bar.clock")
        self.drive("activity:badge:right")

        marker.write_text(str(recorder.pid))
        self.wait_for(lambda: activities()["waiting"] == ["recording"])
        self.drive("activity:badge:right")
        self.assertEqual(self.drive("popup"), "bar.activities.more@bar.clock")
        self.assertEqual(self.drive("popupDuration"), "0")
        self.wait_for(lambda: self.drive("activityReady:Timer") == "true")
        self.drive("chooseActivity:Timer")
        self.wait_for(lambda: self.drive("popup") == "timer@bar.clock")
        self.drive("activity:badge")
        self.assertEqual(self.drive("popup"), "recording@bar.clock")
        recorder.terminate()
        self.wait_for(lambda: self.drive("popup") == "")
        self.assertNotIn("recording", activities()["waiting"])

    def test_stopwatch_shortcut_pauses_or_resumes_without_opening_the_panel(self):
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
bar: {clock: {interactions: {right: "popup:stopwatch"}}}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [stopwatch]}
""")
        self.wait_for(lambda: json.loads(self.ipc("status").stdout).get("activities"))
        self.drive("click:bar.clock:right")
        self.drive("Start")
        self.drive("click:bar.clock:right")

        def island():
            return json.loads(self.ipc("status").stdout)["layout"]["islands"][0]

        running = island()
        self.assertLess(running["x"] + running["width"] - 640, 640 - running["x"])
        self.drive("activity:right")
        self.assertEqual(island(), running)
        self.assertEqual(self.drive("popup"), "")
        self.drive("activity:left")
        self.assertEqual(self.drive("text:Resume"), "yes")
        self.drive("activity:left")
        self.drive("activity:right:enter")
        self.assertEqual(self.drive("popup"), "")
        self.drive("activity:left")
        self.assertEqual(self.drive("text:Pause"), "yes")
        self.assertEqual(self.drive("text:Lap 1"), "no")
        self.assertNotIn("Cannot set activeFocusOnTab", (self.home / "test.log").read_text())

    def test_restored_activities_use_list_order_and_can_move_to_opposite_sides(self):
        self.drive("click:stopwatch")
        self.drive("Start")
        self.drive("click:timer")
        self.drive("Start")
        layout = """
reduced_motion: true
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer, stopwatch]}
"""
        self.layout.write_text(layout)
        self.restart()

        def slots():
            return json.loads(self.ipc("status").stdout)["activities"]

        self.assertEqual(slots()["left"]["current"], "timer")
        self.assertEqual(slots()["right"]["current"], "stopwatch")
        self.layout.write_text(layout.replace("[timer, stopwatch]", "{left: [stopwatch], right: [timer]}"))
        self.wait_for(lambda: slots()["left"]["current"] == "stopwatch")
        self.assertEqual(slots()["right"]["current"], "timer")
        self.drive("activity:right")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.layout.write_text(layout.replace("[timer, stopwatch]", "[stopwatch]"))
        self.wait_for(lambda: not self.drive("popup"))
        self.assertEqual(slots()["left"]["current"], "stopwatch")

    def test_move_calendar_into_the_bar_without_replacing_its_open_panel(self):
        self.drive("click:bar.clock")
        self.drive("Next month")
        selected = self.drive("day")
        self.layout.write_text(self.layout.read_text().replace("[bar.clock,", "[calendar, bar.clock,"))
        self.ipc("reload").check_returncode()

        def calendar_placed():
            state = json.loads(self.ipc("status").stdout)
            self.assertFalse(state["config"]["error"], state["config"]["error"])
            return any(widget["id"] == "calendar" for widget in state["widgets"])

        self.wait_for(calendar_placed)
        self.assertEqual(self.drive("popup"), "calendar@bar.clock")
        self.assertEqual(self.drive("day"), selected)
        self.drive("Copy date")
        self.assertEqual(self.drive("clipboard"), selected.split(",")[0])

    def test_timer_progress_moves_between_seconds_and_stops_on_pause(self):
        self.layout.write_text(self.layout.read_text().replace("duration: 0", "duration: 180"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("click:timer")
        self.wait_for(lambda: self.drive("text:Start") == "yes")
        self.drive("field:min:0")
        self.drive("field:sec:5")
        self.drive("Start")

        def progress():
            return float(self.drive("timerProgress"))

        self.wait_for(lambda: progress() < 0.95)
        samples = set()
        for _ in range(8):
            value = progress()
            if len(samples) == 4 or value <= 0.8:
                break
            samples.add(value)
            time.sleep(0.02)
        self.assertEqual(len(samples), 4)
        self.assertEqual(self.drive("timerColor"), "warm")
        self.drive("Pause")
        self.assertEqual(self.drive("order:Cancel:Resume"), "true")
        self.assertEqual(self.drive("timerColor"), "paused")
        paused = progress()
        time.sleep(0.1)
        self.assertEqual(progress(), paused)
        self.drive("Resume")
        self.wait_for(lambda: progress() < paused)
        self.drive("+1 min")
        self.assertEqual(self.drive("timerColor"), "normal")
        extended = progress()
        self.assertGreater(extended, paused)
        self.wait_for(lambda: progress() < extended)
        self.drive("Cancel")

    def start_shared_timer(self, seconds):
        self.drive("click:timer")
        self.drive("field:min:0")
        self.drive(f"field:sec:{seconds}")
        self.drive("Start")
        saved = self.home / "state/pleat/timer/timer.ini"
        self.wait_for(saved.exists)
        first = self.host
        self.shell = shutil.copytree(self.shell, self.home / "second")
        self.launch()
        self.assertTrue(self.drive("bar:timer"))
        return first, self.host

    def test_concurrent_expiry_sends_one_notice(self):
        first, second = self.start_shared_timer(4)
        notices = self.home / "notices"
        self.wait_for(notices.exists)
        for self.host in [first, second]:
            self.wait_for(lambda: self.drive("bar:timer") == "")
        self.assertEqual(notices.read_text().count("Timer finished"), 1)

    def test_second_bar_cannot_finish_an_extended_timer(self):
        first, second = self.start_shared_timer(8)
        self.host = first
        saved = self.home / "state/pleat/timer/timer.ini"
        original = saved.read_bytes()
        self.drive("+1 min")
        self.wait_for(lambda: saved.read_bytes() != original)
        self.host = second
        self.drive("expire:timer")
        self.wait_for(lambda: self.drive("bar:timer").startswith("01:"))
        self.restart()
        self.assertTrue(self.drive("bar:timer"))
        self.assertFalse((self.home / "notices").exists())

    def test_malformed_timer_recovers_and_announces_once(self):
        saved = self.home / "state/pleat/timer/timer.ini"
        saved.parent.mkdir(parents=True, exist_ok=True)
        saved.write_text("[General]\nsession=broken\n")
        self.restart()
        self.drive("click:timer")
        self.drive("field:min:0")
        self.drive("field:sec:8")
        self.drive("Start")
        self.assertTrue(self.drive("bar:timer"))
        self.drive("expire:timer")
        notices = self.home / "notices"
        self.wait_for(notices.exists)
        self.assertNotIn("broken", saved.read_text())
        self.restart()
        self.assertEqual(self.drive("bar:timer"), "")
        self.assertEqual(notices.read_text().count("Timer finished"), 1)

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

    def test_long_activity_details_wrap_in_a_narrow_panel(self):
        (self.home / "widgets").mkdir()
        (self.home / "widgets/job.yaml").write_text("""
label: |
  Personal archive
  Encrypted drive
  Nightly
icon: J
status: [printf, '%s', '{"enabled":true,"value":"1,284,319 of 2,309,915 files"}']
activity: {field: value}
popup: {width: 240, duration: 0}
""")
        self.layout.write_text("""
reduced_motion: true
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [job]}
""")
        self.wait_for(lambda: self.drive("island:Open") == "yes")
        self.drive("activity:right")
        self.wait_for(lambda: self.drive("text:Personal archive Encrypted drive Nightly") == "yes")
        self.assertEqual(self.drive("text:1,284,319 of 2,309,915 files"), "yes")
        self.assertGreater(float(self.drive("height")), 90)

    def test_command_switch_previews_through_the_status_read(self):
        widgets = self.home / "widgets"
        widgets.mkdir()
        (widgets / "lamp.yaml").write_text("""
icon: L
popup: {duration: 0}
status: [sh, -c, 'while test -f "$HOME/hold"; do sleep 0.02; done; cat "$HOME/state.json"']
action: [sh, -c, 'touch "$HOME/applied"']
""")
        (self.home / "state.json").write_text('{"enabled":false}')
        self.layout.write_text("islands: [{widgets: [lamp]}]")
        self.wait_for(lambda: self.drive("probe:lamp") == "off")
        self.ipc("togglePopup", "lamp").check_returncode()
        self.wait_for(lambda: self.drive("switch") != "loading")
        hold = self.home / "hold"
        hold.touch()
        self.assertEqual(json.loads(self.drive("switch:click")), [True, False, True])
        self.wait_for((self.home / "applied").exists)
        self.assertEqual(self.drive("text:On"), "yes")
        self.assertEqual(json.loads(self.drive("switch")), [True, False, True])
        hold.unlink()
        self.wait_for(lambda: self.drive("switch") == "[false,false,false]")
        self.assertEqual(self.drive("text:Off"), "yes")

    def test_command_activity_confirms_completion_and_recovers_from_invalid_status(self):
        widgets = self.home / "widgets"
        widgets.mkdir()
        state = self.home / "job.json"
        state.write_text('{"enabled":false}')
        done = self.home / "done.json"
        done.write_text('{"enabled":false}')
        (widgets / "job.yaml").write_text(f"""
label: Job
icon: J
status: [cat, {state}]
action: [cp, {done}, {state}]
activity: {{field: progress, unit: "%", shortcut: Finish, completion: Job finished}}
""")
        self.layout.write_text("""
reduced_motion: true
defaults: {popup: {duration: 0}}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [job]}
  - widgets: [job]
""")
        self.wait_for(lambda: self.drive("probe:job") == "off")
        self.assertEqual(self.drive("completion:Job"), "no")

        def update(value, expected):
            state.write_text(value)
            self.drive("refresh:job")
            self.wait_for(lambda: self.drive("probe:job") == expected)

        update('{"enabled":true,"progress":0}', "0%")
        self.wait_for(lambda: self.drive("island:0%") == "yes")
        update("invalid", "failed")
        self.assertEqual(self.drive("island:0%"), "no")
        self.assertEqual(json.loads(self.ipc("status").stdout)["activities"]["failed"], ["job"])
        update('{"enabled":false}', "off")
        self.assertEqual(self.drive("completion:Job"), "no")
        update('{"enabled":true,"progress":72}', "72%")
        self.wait_for(lambda: self.drive("island:72%") == "yes")
        self.drive("activity:right")
        self.wait_for(lambda: self.drive("completion:Job") == "yes")
        self.assertEqual(self.drive("probe:job"), "off")
        self.assertEqual(self.drive("popup"), "")

    def test_activity_and_standalone_panel_have_distinct_bodies(self):
        shutil.copytree(ROOT / "config/examples/widgets", self.home / "widgets")
        (self.home / "Standalone.qml").write_text(
            'import QtQuick\nText { required property var widget; text: "Standalone" }')
        self.layout.write_text("""
defaults: {popup: {duration: 0}}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [tally]}
  - widgets: [tally]
widgets:
  tally: {popup: {qml: Standalone.qml, width: 376}}
""")
        self.wait_for(lambda: self.drive("island:Add") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:0 marks") == "yes")
        self.drive("activity:left")
        self.ipc("togglePopup", "tally").check_returncode()
        self.wait_for(lambda: self.drive("text:Standalone") == "yes")
        self.assertEqual(float(self.drive("width")), 376)

    def test_packaged_activities_keep_separate_counts_through_reload(self):
        examples = ROOT / "config/examples"
        shutil.copytree(examples / "widgets/tally", self.home / "widgets/tally")
        shutil.copyfile(examples / "instances.yaml", self.home / "example.yaml")
        # Keep edits to the example's increment independent of the test inputs.
        layout = """imports: [example.yaml]
widgets:
  sets: {label: Sets}
  reps: {settings: {increment: 2}}
"""
        self.layout.write_text(layout)
        self.wait_for(lambda: self.drive("probe:sets") == "0" and self.drive("probe:reps") == "0")
        self.wait_for(lambda: self.drive("activity:ready") == "yes")
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:0 sets") == "yes")
        self.assertEqual(self.drive("popup"), "sets@bar.clock")
        self.drive("Add")
        self.assertEqual(self.drive("probe:sets"), "1")
        self.assertEqual(self.drive("probe:reps"), "0")
        layout = layout.replace("label: Sets", "label: Rounds")
        self.layout.write_text(layout)
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.assertEqual(self.drive("probe:sets"), "1")
        self.drive("activity:right")
        self.wait_for(lambda: self.drive("text:0 reps") == "yes")
        self.assertEqual(self.drive("popup"), "reps@bar.clock")
        self.drive("Add 2")
        self.assertEqual(self.drive("probe:reps"), "2")
        self.layout.write_text(layout.replace("increment: 2", "increment: 0"))
        self.wait_for(lambda: "widgets.reps.settings.increment" in
                      (json.loads(self.ipc("status").stdout)["config"]["error"] or ""))
        self.assertEqual(self.drive("text:2 reps"), "yes")
        self.layout.write_text(layout.replace("increment: 2", "increment: 3"))
        self.wait_for(lambda: self.drive("text:Add 3") == "yes")
        self.assertFalse(json.loads(self.ipc("status").stdout)["config"]["error"])
        self.drive("Add 3")
        self.assertEqual(self.drive("probe:reps"), "5")
        self.assertEqual(self.drive("probe:sets"), "1")

    def test_clock_instances_persist_independent_zones(self):
        self.layout.write_text("""
islands: [{widgets: [home, away]}]
widgets:
  home: {use: clock}
  away: {use: clock}
""")
        self.restart()
        self.drive("zone:home:Asia/Tokyo")
        self.drive("zone:away:UTC")
        self.restart()
        self.assertEqual(self.drive("savedZone:home"), "Asia/Tokyo")
        self.assertEqual(self.drive("savedZone:away"), "UTC")

    def test_qml_activity_keeps_state_through_visual_edits_and_reloads_its_source(self):
        widgets = shutil.copytree(ROOT / "config/examples/widgets", self.home / "widgets")
        layout = """
reduced_motion: true
defaults: {popup: {duration: 0}}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [tally]}
"""
        self.layout.write_text(layout)
        self.wait_for(lambda: self.drive("island:Add") == "yes")
        self.drive("activity:right:enter")
        self.assertEqual(self.drive("probe:tally"), "1")
        self.layout.write_text(layout + "widgets: {tally: {label: Counter}}")
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.drive("activity:left")
        self.wait_for(lambda: self.drive("text:1 mark") == "yes")
        self.assertEqual(self.drive("popup"), "tally@bar.clock")
        self.drive("Add")
        self.assertEqual(self.drive("probe:tally"), "2")
        self.drive("Reset")
        self.assertEqual(self.drive("probe:tally"), "0")
        self.drive("activity:left")
        component = widgets / "tally" / "Tally.qml"
        original = component.read_text()
        component.write_text(original.replace("bool active", "bool typo"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["activities"]["failed"] == ["tally"])
        component.write_text(original.replace("count: 0", "count: 7"))
        self.wait_for(lambda: self.drive("probe:tally") == "7")
        self.drive("activity:right")
        self.assertEqual(self.drive("probe:tally"), "8")

    def test_island_completions_wait_their_turn_and_clear_on_restart_or_removal(self):
        (self.home / "widgets").mkdir()
        (self.home / "widgets/study.yaml").write_text("source: timer\nlabel: Study\n")
        layout = """
reduced_motion: true
defaults: {popup: {duration: 0}}
bar: {clock: {interactions: {middle: "popup:timer"}}}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer, study], completion_ms: 900}
"""
        self.layout.write_text(layout)
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("expire:timer")
        self.drive("expire:study")
        self.wait_for(lambda: self.drive("completion:Timer") == "yes")
        self.assertEqual(self.drive("completion:Study"), "no")
        self.wait_for(lambda: self.drive("completion:Study") == "yes")
        self.wait_for(lambda: self.drive("completion:Study") == "no")
        self.drive("expire:timer")
        self.wait_for(lambda: self.drive("completion:Timer") == "yes")
        self.drive("click:bar.clock:middle")
        self.assertEqual(self.drive("popup"), "timer@bar.clock")
        self.drive("Start")
        self.assertEqual(self.drive("completion:Timer"), "no")
        self.drive("click:bar.clock:middle")
        self.drive("expire:study")
        self.wait_for(lambda: self.drive("completion:Study") == "yes")
        self.layout.write_text(layout.replace("[timer, study]", "[timer]"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.assertEqual(self.drive("completion:Study"), "no")

    def test_disabling_island_completions_keeps_the_desktop_notice(self):
        layout = """
reduced_motion: true
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer], completion_ms: 5000}
"""
        self.layout.write_text(layout)
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.drive("expire:timer")
        self.wait_for(lambda: self.drive("completion:Timer") == "yes")
        self.layout.write_text(layout.replace("5000", "0"))
        self.wait_for(lambda: self.drive("completion:Timer") == "no")
        self.drive("expire:timer")
        notices = self.home / "notices"
        self.wait_for(lambda: notices.exists() and notices.read_text().count("Timer finished") == 2)
        self.assertEqual(self.drive("completion:Timer"), "no")

    def test_stopwatch_display_resyncs_when_reopened_running_and_paused(self):
        def reading():
            digits, elapsed, laps = json.loads(self.drive("stopwatch"))
            minutes, seconds = digits.split(":")
            return int(minutes) * 6000 + round(float(seconds) * 100), elapsed, laps

        self.drive("click:stopwatch")
        self.drive("Start")
        self.wait_for(lambda: reading()[0] > 0)
        self.drive("Lap")
        first, _, laps = reading()
        self.assertGreater(laps[0], 0)
        self.drive("click:stopwatch")
        time.sleep(0.12)
        self.drive("click:stopwatch")
        self.assertGreater(reading()[0], first)
        self.restart()
        self.drive("click:stopwatch")
        self.drive("Pause")
        paused, elapsed, saved = reading()
        self.assertEqual(saved, laps)
        self.assertGreater(elapsed, laps[0])
        self.assertEqual(paused, elapsed // 10)
        self.drive("click:stopwatch")
        self.drive("click:stopwatch")
        self.assertEqual(reading(), (paused, elapsed, saved))
        self.drive("Reset")
        self.assertEqual(reading(), (0, 0, []))

    def test_stopwatch_laps_and_pause_survive_restart(self):
        self.drive("click:stopwatch")
        self.drive("Start")
        time.sleep(0.1)
        self.drive("Lap")
        self.drive("Pause")
        self.restart()
        self.drive("click:stopwatch")
        self.assertEqual(self.drive("order:Reset:Resume"), "true")
        self.assertEqual(self.drive("text:Lap time"), "yes")
        self.assertEqual(self.drive("text:Total"), "yes")
        self.assertEqual(self.drive("text:Lap 1"), "yes")
        self.drive("Resume")
        self.drive("Lap")
        self.drive("Pause")
        self.assertEqual(self.drive("text:Lap 2"), "yes")
        self.assertEqual(self.drive("fastest"), "true")
        self.drive("Reset")
        self.assertEqual(self.drive("text:Lap time"), "no")
        self.assertEqual(self.drive("bar:stopwatch"), "")

    def test_world_clock_reserves_cities_including_local_once(self):
        self.env["TZ"] = "Asia/Tokyo"
        slow = self.home / "slow-catalog"
        slow.write_text('#!/bin/sh\ntouch "$HOME/loading"\n'
                        'while [ ! -f "$HOME/ready" ]; do sleep .05; done\n'
                        'exec "$REAL_PLEAT" "$@"\n')
        slow.chmod(0o755)
        self.env.update(PLEAT_EXECUTABLE=str(slow), REAL_PLEAT=str(ROOT / "pleat"))
        self.restart()
        self.drive("zone:bar.clock:America/New_York")
        self.drive("click:world-clock")
        try:
            self.wait_for(lambda: (self.home / "loading").exists())
            height = self.drive("height")
            clock_width = self.drive("widgetWidth:bar.clock")
        finally:
            (self.home / "ready").touch()
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.assertEqual(self.drive("height"), height)
        self.assertEqual(self.drive("widgetWidth:bar.clock"), clock_width)

    def test_city_search_follows_daylight_saving_with_the_same_query(self):
        self.mock_zones()
        self.catalog.write_text(self.rules)
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "UTC,Asia/Tokyo")
        self.drive("+ Add city")
        self.assertEqual(self.drive("filter:new york"), "America/New_York")
        self.assertEqual(self.drive("filter:UTC-05:00"), "America/New_York")
        self.drive(f"tick:{self.jump}")
        self.assertEqual(self.drive("filter"), "")
        self.assertEqual(self.drive("filter:utc-4:00"), "America/New_York")

    def test_globe_projects_only_visible_locations_after_catalog_replacement(self):
        self.mock_zones()
        data = json.loads(self.rules)
        data["cities"]["Asia/Tokyo"]["point"] = [0, 89]
        data["cities"]["America/New_York"]["point"] = [0, -91]
        self.catalog.write_text(json.dumps(data))
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "UTC,Asia/Tokyo")
        self.drive("Globe")
        self.assertEqual(self.drive("world:pins:0"), "Asia/Tokyo")
        self.assertEqual(self.drive("world:pins:180"), "America/New_York")
        del data["cities"]["Asia/Tokyo"]["point"]
        data["cities"]["America/New_York"]["point"] = [0, 0]
        self.catalog.write_text(json.dumps(data))
        self.drive(f"tick:{self.jump + 120}")
        self.wait_for(lambda: self.drive("world:pins:0") == "America/New_York")

    def test_world_clock_city_search_and_removal(self):
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.drive("+ Add city")
        self.drive("search:Kathmandu")
        self.wait_for(lambda: self.drive("text:Kathmandu") == "yes")
        self.drive("Remove Tokyo")
        self.restart()
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Kathmandu") == "yes")
        self.assertEqual(self.drive("text:Tokyo"), "no")
        self.wait_for(lambda: self.drive("text:5h 45m ahead") == "yes"
                      or self.drive("text:Tomorrow · 5h 45m ahead") == "yes")

    def test_world_clock_undo_survives_reopen_until_cities_change(self):
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.drive("Set Tokyo as home")
        self.drive("Remove Tokyo")
        self.drive("click:world-clock")
        self.wait_for(lambda: not self.drive("popup"))
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "UTC")
        self.drive("Undo")
        self.assertEqual(self.drive("world:order"), "Asia/Tokyo,UTC")
        self.drive("Remove Tokyo")
        self.layout.write_text(self.layout.read_text().replace("Asia/Tokyo", "Australia/Sydney"))
        self.wait_for(lambda: self.drive("text:Sydney") == "yes")
        self.assertEqual(self.ipc("drive", "Undo").stdout.strip(), "missing")

    def test_world_clock_preview_and_format(self):
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.drive("world:right")
        self.assertEqual(self.drive("text:Preview +15m"), "yes")
        self.drive("world:scrub:Tokyo")
        instant = int(self.drive("world:preview"))
        self.assertEqual(instant % 1440, 21 * 60)
        self.assertRegex(self.drive("world:homeDetail"), r"^Home · \w+, \d{1,2} \w+$")
        self.drive("world:right:shift")
        self.assertEqual(int(self.drive("world:preview")), instant + 60)
        self.drive("world:escape")
        self.assertEqual(self.drive("world:preview"), "-1")
        self.drive("right:bar.clock")
        if not self.drive("popup"):
            self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.drive("world:scrub:Tokyo")
        self.assertEqual(self.drive("text:6:00 AM"), "yes")
        self.assertEqual(self.drive("text:9:00 PM"), "yes")
        self.drive("Now")
        self.assertEqual(self.drive("world:preview"), "-1")

    def test_world_clock_escape_works_from_globe_and_header(self):
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        for header in (False, True):
            self.drive("Globe")
            self.assertEqual(self.drive("world:view"), "globe")
            if header:
                self.assertEqual(self.drive("world:focusBack"), "true")
            self.drive("world:escape")
            self.assertTrue(self.drive("popup"))
            self.assertEqual(self.drive("world:view"), "list")
        self.drive("world:escape")
        self.assertFalse(self.drive("popup"))

    def test_world_clock_globe_transition(self):
        self.layout.write_text(self.layout.read_text().replace("duration: 0", "duration: 120"))
        self.restart()
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:view") == "list" and self.drive("text:Tokyo") == "yes")
        self.assertEqual(self.drive("world:view:Globe"), "moving")
        self.drive("world:escape")
        self.assertEqual(self.drive("world:view"), "list")
        self.drive("world:view:Globe")
        self.wait_for(lambda: self.drive("world:view") == "globe")
        self.drive("world:view:Back")
        self.wait_for(lambda: self.drive("world:view") == "list")
        self.drive("Globe")
        self.assertEqual(self.drive("world:view"), "globe")

        self.drive("Jump to city")
        self.drive("search:Nepal")
        self.assertEqual(self.drive("world:centered"), "true")

    def test_reduced_motion_opens_globe_without_travel(self):
        self.layout.write_text("reduced_motion: true\n" + self.layout.read_text().replace("duration: 0", "duration: 120"))
        self.restart()
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:view") == "list" and self.drive("text:Tokyo") == "yes")
        self.assertEqual(self.drive("world:view:Globe"), "globe")
        self.assertEqual(self.drive("world:view:Back"), "list")

    def test_world_clock_globe_order_and_home(self):
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("text:Tokyo") == "yes")
        self.drive("Globe")
        self.assertEqual(self.drive("world:hover:Asia/Seoul"), "Asia/Seoul")
        self.assertEqual(self.drive("text:Tokyo"), "yes")
        self.assertEqual(self.drive("world:pin:Asia/Seoul"), "Asia/Seoul")
        self.assertLess(float(self.drive("world:rotate")), -10)
        self.drive("Jump to city")
        self.drive("search:Nepal")
        self.wait_for(lambda: self.drive("text:Kathmandu") == "yes")
        self.drive("+ Add city")
        self.drive("Back")
        self.drive("world:drag:Kathmandu")
        order = "UTC,Asia/Kathmandu,Asia/Tokyo"
        self.assertEqual(self.drive("world:order"), order)
        self.drive("Set Tokyo as home")
        self.drive("Remove Tokyo")
        self.assertEqual(self.drive("world:order"), "UTC,Asia/Kathmandu")
        self.drive("Undo")
        self.restart()
        self.drive("click:world-clock")
        self.wait_for(lambda: self.drive("world:order") == "Asia/Tokyo,UTC,Asia/Kathmandu")
        self.drive("Set UTC as home")
        self.assertEqual(self.drive("world:order"), order)
        self.drive("Remove Tokyo")
        self.drive("world:right")
        self.assertRegex(self.drive("world:homeDetail"), r"^Home · \w+, \d{1,2} \w+$")
        self.drive("Remove Kathmandu")
        self.drive("+ Add city")
        self.drive("search:UTC+05:45")
        self.wait_for(lambda: self.drive("world:order") == "UTC,Asia/Kathmandu")
