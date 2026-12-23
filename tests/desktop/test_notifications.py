"""Exercise the notification panel without touching the desktop service or history."""

import json
import shutil
import subprocess
import time

from .pleat_cli import ROOT
from .sway import SwayTest


class NotificationSession(SwayTest):
    widgets = "notifications"
    options = "widgets: {notifications: {popup: {duration: 1}}}"

    def setUp(self):
        super().setUp()
        self.store = self.home / ".local/state/omarchy/notifications"
        self.store.mkdir(parents=True)
        helper = self.home / "omarchy-shell"
        helper.write_text("""#!/bin/sh
cd "$HOME" || exit 1
[ "$1" = notifications ] && [ ! -f offline ] || exit 1
case "$2" in
    isDnd)
        if [ -f hold-read ]; then touch verifying; fi
        while [ -f hold-read ]; do sleep 0.02; done
        cat dnd ;;
    count) cat popup-count ;;
    setDnd|toggleDnd)
        while [ -f hold-write ]; do sleep 0.02; done
        if [ "$2" = setDnd ]; then new=$3
        elif [ "$(cat dnd)" = on ]; then new=off
        else new=on; fi
        [ -f reject ] || echo "$new" > dnd
        echo "$new" ;;
    dismissAll) touch dismissed; echo 0 > popup-count; echo ok ;;
    *) exit 2 ;;
esac
""")
        helper.chmod(0o755)
        (self.home / "dnd").write_text("off")
        layout = self.home / "pleat.yaml"
        layout.write_text(f"islands: [{{widgets: [{self.widgets}], position: right}}]\n"
                          + self.options)
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        self.env["PLEAT_EXECUTABLE"] = str(ROOT / "pleat")
        self.env["PLEAT_SNAPSHOT"] = subprocess.check_output(
            [ROOT / "pleat", "check", "--json", "--config", layout], env=self.env, text=True)
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        panel = shell / "widgets" / "notifications" / "NotificationsPanel.qml"
        panel.write_text(panel.read_text().replace(
            "id: list\n", "id: list; readonly property alias scrollMotion: motion\n", 1))
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: pointer; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const button = bar.findWidget("notifications")
                if (action === "settled")
                    return button.page.host.fold === 1 && button.page.blend === 1 && button.popupOpen ? "ok" : ""
                if (action === "released") return !button.page.item ? "ok" : ""
                if (action === "reopen" || action === "switch" || action === "close") {
                    const panel = button.page.panel
                    const reader = button.provider.feed.reader
                    const target = action === "switch" ? bar.findWidget("timer") : button
                    target.click("left", true)
                    if (button.provider.expanded) return "still reading"
                    if (button.page.panel !== panel) return "lost outgoing panel"
                    if (action === "close") return "ok"
                    button.click("left", true)
                    if (button.page.panel !== panel || !button.provider.expanded ||
                        button.provider.feed.reader === reader) return "wrong session"
                    return "ok"
                }
                if (action === "unread") return button.unread ? "ok" : ""
                if (action === "seen") return !button.unread && !button.provider.expanded ? "ok" : ""
                if (action === "refresh") { button.provider.refresh(); return "ok" }
                if (action === "left" || action === "right") { button.click(action, true); return "ok" }
                function shown(text) {
                    return find(button.page.item, text) === "ok"
                }
                function find(item, action) {
                    if (!item || !item.visible) return ""
                    if (item instanceof SwitchMark) {
                        if (action === "click switch") {
                            pointer.mouseClick(item)
                            return "ok"
                        }
                        if (action === "switch on" && item.displayedChecked) return "ok"
                        if (action === "switch off" && !item.displayedChecked) return "ok"
                    }
                    if (item.currentItem && action === "hide newer") {
                        item.hideKeys(Array.from({length: 101}, (_, i) => String(i)))
                        return "ok"
                    }
                    if (item.panelScroll && action === "outer offset")
                        return item.panelScroll.scrolling ? "moving" : String(Math.round(item.contentY))
                    if (item.currentItem && action.startsWith("drag ")) {
                        const [dx, dy] = action.slice(5).split(" ").map(Number)
                        pointer.mouseDrag(item, item.width / 2, 40, dx, dy, Qt.LeftButton, Qt.NoModifier, 40)
                        return "ok"
                    }
                    if (item.currentItem && action.startsWith("scroll ")) {
                        if (action === "scroll settled" && item.scrollMotion.scrolling) return "moving"
                        for (const input of action.slice(7).split(",")) {
                            if (input === "bottom") item.positionViewAtEnd()
                            if (input === "top") item.positionViewAtBeginning()
                            if (input === "down") item.scrollMotion.scroll(-24, -2, Qt.ScrollUpdate)
                            if (input === "wheel") item.scrollMotion.scroll(-120, -15, Qt.NoScrollPhase)
                            if (input === "finger") item.scrollMotion.scroll(24, 2, Qt.ScrollUpdate)
                            if (input === "tiny") item.scrollMotion.scroll(3, 0, Qt.ScrollUpdate)
                        }
                        return String(Math.round(item.contentY - item.originY))
                    }
                    if (item.currentItem && action === "expand") {
                        item.forceActiveFocus()
                        item.toggle(0)
                        return "ok"
                    }
                    if (item.currentItem && action === "reverse") {
                        item.toggle(2, true)
                        item.toggle(2, true)
                        item.toggle(2, true)
                        return "ok"
                    }
                    if (item.currentItem && action === "revealed") {
                        const card = item.currentItem
                        if (card.reveal === 1 && card.y + card.height <= item.contentY + item.height + 1)
                            return "ok"
                    }
                    if (item.currentItem && action === "collapse") {
                        item.toggle(item.currentIndex, true)
                        return "ok"
                    }
                    if (item.currentItem && action === "restored" && !item.currentItem.reveal &&
                        item.atYBeginning) return "ok"
                    if (item instanceof NotificationCard && action === (item.unread ? "new " : "old ") + item.summary)
                        return "ok"
                    if (action === "static " + item.summary && item.expandable === false) return "ok"
                    if (item.activeFocus && item.currentItem?.expanded &&
                        action === "reading " + item.currentItem.summary) return "ok"
                    if (action === "reverse clear" && item.label === "Clear all") {
                        pointer.mouseClick(item)
                        if (item.label !== "Undo" || !item.enabled || !shown("Recent")) return "blocked"
                        pointer.mouseClick(item)
                        return item.label === "Clear all" && shown("Recent · 5") ? "ok" : "blocked"
                    }
                    if (action === "keyboard clear" && item.label === "Clear all") {
                        item.forceActiveFocus()
                        pointer.keyClick(Qt.Key_Space)
                        if (item.label !== "Undo" || !shown("No recent notifications") || shown("Note 0"))
                            return "pending"
                        pointer.keyClick(Qt.Key_Return)
                        return item.label === "Clear all" && shown("Note 0") ? "ok" : "pending"
                    }
                    if (action === "Popups dismissed" && item.Accessible.name === action)
                        return item.content.some(child => child.fallback === "✓")
                            && !item.content.some(child => child instanceof PanelHint && child.active) ? "ok" : "waiting"
                    if (item.label === action || (item.activated && item.Accessible.name === action)) {
                        if (!item.enabled || item.busy) return "disabled"
                        if (item.toggled) item.activate()
                        else pointer.mouseClick(item)
                        return "ok"
                    }
                    if (item.text === action) return "ok"
                    for (const child of item.children) {
                        const result = find(child, action)
                        if (result) return result
                    }
                    return ""
                }
                return find(button.page.item, action)
            }
        """))
        self.host = self.start("qs", "-n", "-p", shell)
        self.expect(False)

    def drive(self, action):
        self.wait_for(lambda: self.ipc("drive", action).stdout.strip() == "ok")

    def expect(self, dnd):
        def matches():
            self.assertIsNone(self.host.poll(), (self.home / "test.log").read_text())
            result = self.ipc("status")
            if result.returncode or not result.stdout.lstrip().startswith("{"):
                return False
            widget = json.loads(result.stdout)["widgets"][0]
            return widget["visible"] and widget["notifications"] == {"available": dnd is not None, "dnd": dnd}
        self.wait_for(matches)

    def write(self, name, data):
        pending = self.store / "pending"
        pending.write_text(json.dumps(data))
        pending.replace(self.store / name)


class NotificationLifecycleTest(NotificationSession):
    widgets = "notifications, timer"
    options = ""

    def test_closing_and_switching_end_the_read_session_before_releasing_the_panel(self):
        self.drive("left")
        self.drive("No recent notifications")
        self.drive("settled")
        self.assertEqual(self.ipc("drive", "close").stdout.strip(), "ok")
        self.write("live.json", [dict(key="late", ts=time.time(), summary="After close")])
        self.drive("released")
        self.drive("unread")
        self.drive("left")
        self.drive("new After close")
        for action in ("reopen", "switch"):
            self.drive("settled")
            self.assertEqual(self.ipc("drive", action).stdout.strip(), "ok")
            self.drive("old After close")


class NotificationsTest(NotificationSession):
    def test_switch_moves_before_write_and_reverts_if_verification_fails(self):
        self.drive("left")
        self.drive("No recent notifications")
        (self.home / "reject").touch()
        write = self.home / "hold-write"
        read = self.home / "hold-read"
        write.touch()
        read.touch()
        self.drive("click switch")
        self.drive("switch on")
        self.expect(False)
        write.unlink()
        self.wait_for((self.home / "verifying").exists)
        self.drive("switch on")
        read.unlink()
        self.drive("Do Not Disturb unchanged")
        self.drive("switch off")
        self.expect(False)

    def test_controls_verify_state_and_recover_from_service_loss(self):
        self.drive("right")
        self.expect(True)
        self.drive("left")
        (self.home / "reject").touch()
        self.drive("Do Not Disturb")
        self.drive("Do Not Disturb unchanged")
        self.expect(True)
        (self.home / "reject").unlink()
        self.drive("Do Not Disturb")
        self.expect(False)
        (self.home / "offline").touch()
        self.drive("refresh")
        self.expect(None)
        self.drive("Notifications unavailable")
        (self.home / "offline").unlink()
        self.drive("refresh")
        self.expect(False)

    def test_unread_survives_dnd_and_tracks_cards_across_openings(self):
        self.drive("right")
        self.expect(True)
        first = {"key": "first", "ts": time.time(), "summary": "Private title"}
        self.write("live.json", [first])
        self.drive("unread")
        self.assertNotIn("Private title", self.ipc("status").stdout)
        self.drive("left")
        self.drive("new Private title")
        self.assertEqual(self.ipc("drive", "unread").stdout.strip(), "")
        self.write("history.json", [dict(first, closed_ts=time.time())])
        self.write("live.json", [])
        self.drive("left")
        self.drive("seen")
        self.drive("left")
        self.drive("old Private title")
        self.drive("left")
        self.drive("seen")
        # Two senders can use the same timestamp.
        self.write("live.json", [dict(first, key="second", summary="Another")])
        self.drive("unread")
        self.drive("left")
        self.drive("new Another")
        self.drive("old Private title")
        self.write("live.json", [dict(first, key="third", ts=time.time(), summary="Latest")])
        self.drive("new Latest")
        self.drive("left")
        self.drive("seen")

    def test_seen_notifications_stay_seen_after_restart(self):
        row = {"key": "persist", "ts": time.time(), "summary": "Sensitive"}
        self.write("history.json", [dict(row, closed_ts=time.time())])
        self.drive("unread")
        self.drive("left")
        self.drive("new Sensitive")
        self.drive("left")
        self.drive("seen")
        self.host.terminate()
        self.host.wait(5)
        self.host = self.start("qs", "-n", "-p", self.home / "ui")
        self.expect(False)
        self.drive("left")
        self.drive("old Sensitive")

    def test_failed_read_does_not_acknowledge_an_unseen_notification(self):
        row = {"key": "retry", "ts": time.time(), "summary": "Try again"}
        self.write("live.json", [row])
        self.drive("unread")
        self.write("history.json", {})
        self.drive("left")
        self.drive("History unavailable")
        self.drive("left")
        self.drive("unread")
        self.write("history.json", [])
        self.drive("left")
        self.drive("new Try again")

    def test_panel_follows_store_without_exposing_messages_in_status(self):
        self.drive("left")
        self.drive("No recent notifications")
        self.assertEqual(self.ipc("drive", "Dismiss popups").stdout.strip(), "")
        row = {"key": "one", "ts": time.time(), "app": "Mail", "summary": "Private message",
               "body": "<b>Plain text</b>\nA second line to expand.", "urgency": 2}
        self.write("live.json", [row])
        self.drive("Private message")
        self.drive(row["body"])
        self.assertNotIn("Private message", self.ipc("status").stdout)
        self.drive("expand")
        self.drive("reading Private message")
        self.drive("Dismiss popups")
        self.wait_for((self.home / "dismissed").exists)
        self.drive("Popups dismissed")
        self.write("history.json", [dict(row, closed_ts=time.time(), summary="Archived")])
        self.write("live.json", [dict(row, key="two", ts=time.time(), summary="Newer")])
        self.drive("Newer")
        self.drive("reading Archived")

    def test_feed_coalesces_changes_during_reads_and_rechecks_metadata_on_close(self):
        # Hold the completed snapshot so new file events arrive during the read.
        wrapper = self.home / "timeout"
        wrapper.write_text("""#!/bin/sh
case "$*" in
    *notification-feed)
        /usr/bin/timeout "$@" || exit 1
        echo read >> "$HOME/reads"
        while [ -f "$HOME/hold" ]; do sleep 0.02; done ;;
    *) exec /usr/bin/timeout "$@" ;;
esac
""")
        wrapper.chmod(0o755)
        reads = self.home / "reads"
        hold = self.home / "hold"
        hold.touch()
        self.drive("left")
        self.wait_for(reads.exists)
        for i in range(3):
            self.write("live.json", [dict(key=str(i), ts=time.time(), summary=f"Arrival {i}")])
        time.sleep(0.25)
        hold.unlink()
        self.drive("Arrival 2")
        time.sleep(2.1)
        self.assertEqual(reads.read_text().splitlines(), ["read", "read"])
        hold.touch()
        self.write("live.json", [dict(key="late", ts=time.time(), summary="Late")])
        self.wait_for(lambda: len(reads.read_text().splitlines()) == 3)
        try:
            self.drive("left")
            # The closed panel must recover via metadata while the full read is blocked.
            self.drive("unread")
            self.assertNotIn("Late", self.ipc("status").stdout)
        finally:
            hold.unlink()

    def test_open_history_expires_without_a_file_change(self):
        self.write("history.json", [dict(key="old", ts=time.time() - 86400,
                                         closed_ts=time.time() - 86398, summary="Expiring")])
        self.drive("left")
        self.drive("Expiring")
        self.drive("No recent notifications")

    def test_transient_popup_uses_service_count_even_without_live_files(self):
        self.write("live.json", [])
        (self.home / "popup-count").write_text("1")
        self.drive("left")
        self.drive("No recent notifications")
        self.drive("Dismiss popups")
        self.wait_for((self.home / "dismissed").exists)
        self.drive("Popups dismissed")

    def test_history_only_offers_expansion_for_truncated_cards(self):
        now = time.time()
        self.write("history.json", [
            {"key": str(i), "ts": now - i, "closed_ts": now, "summary": f"Message {i}",
             "body": "Short" if i != 2 else "A longer line of text. " * 5}
            for i in range(5)
        ])
        self.drive("left")
        self.drive("static Message 0")
        self.assertEqual(self.ipc("drive", "Dismiss popups").stdout.strip(), "")
        self.drive("expand")
        self.assertEqual(self.ipc("drive", "reading Message 0").stdout.strip(), "")
        self.drive("reverse")
        self.drive("revealed")
        self.drive("reading Message 2")
        self.drive("collapse")
        self.drive("restored")

    def test_drag_dismisses_only_the_swiped_notification(self):
        now = time.time()
        first = {"key": "one", "ts": now, "summary": "Update", "body": "Details " * 12}
        second = dict(first, key="two", ts=now - 1, closed_ts=now, body="Short")
        self.write("live.json", [first])
        self.write("history.json", [second])
        self.drive("left")
        self.drive("Recent · 2")
        self.drive("expand")
        self.drive("drag 35 0")
        self.drive("reading Update")
        self.drive("drag -145 0")
        self.drive("Recent · 1")
        self.drive("static Update")
        self.assertFalse((self.home / "dismissed").exists())
        self.drive("left")
        self.write("live.json", [])
        self.write("history.json", [dict(first, closed_ts=now), second])
        self.drive("left")
        self.drive("Recent · 1")
        self.drive("static Update")
        self.drive("drag 145 0")
        self.drive("No recent notifications")
        self.assertEqual(len(json.loads((self.store / "history.json").read_text())), 2)

    def test_clear_all_and_undo_only_affect_the_current_batch(self):
        now = time.time()
        live = {"key": "live", "ts": now, "summary": "Live popup"}
        history = [dict(live, key=str(i), ts=now - i, closed_ts=now, summary=f"Note {i}")
                   for i in range(1, 7)]
        self.write("live.json", [live])
        self.write("history.json", history)
        self.drive("left")
        self.drive("Recent · 7")
        self.drive("drag -145 0")
        self.drive("Recent · 6")
        self.drive("Clear all")
        self.drive("No recent notifications")
        self.assertFalse((self.home / "dismissed").exists())
        self.assertEqual(json.loads((self.store / "history.json").read_text()), history)
        self.write("live.json", [live, dict(live, key="new", ts=time.time(), summary="New arrival")])
        self.drive("New arrival")
        self.drive("Recent · 1")
        self.drive("Undo")
        self.drive("Recent · 7")
        self.drive("New arrival")
        self.assertEqual(self.ipc("drive", "Live popup").stdout.strip(), "")
        self.drive("Clear all")
        self.drive("No recent notifications")
        self.drive("left")
        self.drive("left")
        self.drive("No recent notifications")
        self.assertEqual(self.ipc("drive", "Clear all").stdout.strip(), "")
        self.drive("Undo")
        self.drive("Recent · 7")

    def test_sticky_dismissal_survives_more_than_a_hundred_newer_hides(self):
        self.write("live.json", [{"key": "sticky", "ts": time.time(), "summary": "Sticky"}])
        self.drive("left")
        self.drive("Sticky")
        self.drive("Clear all")
        self.drive("No recent notifications")
        self.write("history.json", [dict(key="1", ts=time.time(), closed_ts=time.time(), summary="New")])
        self.drive("New")
        self.drive("hide newer")
        self.write("history.json", [])
        self.drive("left")
        self.drive("left")
        self.drive("No recent notifications")

    def test_nested_scroll_hands_off_at_both_ends(self):
        layout = self.home / "pleat.yaml"
        layout.write_text(layout.read_text().replace("duration: 1", "duration: 0, height: 240"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        now = time.time()
        self.write("history.json", [dict(key=str(i), ts=now - i, closed_ts=now, summary="Test")
                                    for i in range(10)])
        self.drive("left")
        self.drive("Recent · 10")
        self.ipc("drive", "scroll bottom,wheel")
        self.wait_for(lambda: self.ipc("drive", "outer offset").stdout.strip() == "60")
        self.ipc("drive", "scroll down")
        self.wait_for(lambda: self.ipc("drive", "outer offset").stdout.strip() == "64")
        self.ipc("drive", "scroll finger")
        self.assertEqual(self.ipc("drive", "outer offset").stdout.strip(), "64")
        self.ipc("drive", "scroll top,finger")
        self.wait_for(lambda: self.ipc("drive", "outer offset").stdout.strip() == "60")

    def test_clear_can_reverse_immediately_and_keyboard_skips_motion(self):
        now = time.time()
        self.write("history.json", [
            {"key": str(i), "ts": now - i, "closed_ts": now, "summary": f"Note {i}"}
            for i in range(5)
        ])
        self.drive("left")
        self.drive("Recent · 5")
        self.assertEqual(self.ipc("drive", "reverse clear").stdout.strip(), "ok")
        self.assertEqual(self.ipc("drive", "keyboard clear").stdout.strip(), "ok")
        self.drive("Recent · 5")

    def test_vertical_drag_scrolls_without_dismissing_cards(self):
        now = time.time()
        self.write("history.json", [
            {"key": str(i), "ts": now - i, "closed_ts": now, "summary": f"Note {i}", "body": "Text"}
            for i in range(8)
        ])
        self.drive("left")
        self.drive("Recent · 8")
        self.drive("drag 0 -110")
        self.wait_for(lambda: self.ipc("drive", "scroll settled").stdout.strip() not in ("", "0", "moving"))
        self.drive("Recent · 8")

    def test_wheel_accumulates_and_trackpad_takes_over_immediately(self):
        now = time.time()
        self.write("history.json", [
            {"key": str(i), "ts": now - i, "closed_ts": now, "summary": f"Note {i}", "body": "Text"}
            for i in range(8)
        ])
        self.drive("left")
        self.drive("Note 0")

        def offset(inputs):
            return self.ipc("drive", "scroll " + inputs).stdout.strip()

        self.assertEqual(offset("wheel,wheel,wheel"), "0")
        self.wait_for(lambda: offset("settled") == "180")
        self.assertEqual(offset("wheel,finger,finger,tiny"), "172")
        self.assertEqual(offset("settled"), "172")

        layout = self.home / "pleat.yaml"
        original = layout.read_text()
        layout.write_text("trackpad_speed: 3\n" + original)
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 2)
        self.assertEqual(offset("finger"), "166")

        layout.write_text(layout.read_text().replace("popup:", "trackpad_speed: 1.5, popup:"))
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["config"]["revision"] == 3)
        self.assertEqual(offset("finger"), "163")
