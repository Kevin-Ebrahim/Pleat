"""Use real Quickshell discovery and transport on a private MPRIS bus."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class MediaTest(SwayTest):
    def setUp(self):
        super().setUp()
        address = f"unix:path={self.home}/bus"
        self.env["DBUS_SESSION_BUS_ADDRESS"] = address
        self.start("dbus-daemon", "--session", "--nofork", "--address=" + address)
        self.wait_for((self.home / "bus").is_socket)
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [media, audio]}]\n"
                          "widgets: {media: {show_label: true, popup: {duration: 0, width: 240}}}")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const button = bar.findWidget("media")
                if (action === "right") { button.click("right"); return "" }
                if (action === "open") { button.click("left"); return "" }
                function find(item, match) {
                    if (match(item)) return item
                    for (const child of item.children) {
                        const result = find(child, match)
                        if (result) return result
                    }
                }
                const page = button.page.item
                const players = find(page, item => item.describe && item.alignRight)
                if (action === "players") {
                    players.forceActiveFocus()
                    keys.keyClick(Qt.Key_Space)
                    return players.popup.visible ? "" : "missing"
                }
                if (action === "focus Radio") {
                    keys.keyClick(Qt.Key_Down)
                    return players.model[players.highlightedIndex]?.player?.identity ?? "missing"
                }
                if (action === "confirm") { keys.keyClick(Qt.Key_Return); return "" }
                if (action.startsWith("choose ")) {
                    if (!players.popup.visible) return "missing"
                    const index = players.model.findIndex(row => players.describe(row).label === action.slice(7))
                    const row = players.popup.contentItem.itemAtIndex(index)
                    if (!row) return "missing"
                    keys.mouseClick(row)
                    return ""
                }
                if (action.startsWith("caption ")) {
                    const text = action.slice(8)
                    const item = find(players.popup.contentItem, i => i.visible && i.text === text)
                        ?? find(page, i => i.visible && i.text === text)
                    return item ? String(item.mapToItem(page, 0, 0).y) : "missing"
                }
                if (action === "speed") {
                    const speed = find(page, i => i.describe && !i.alignRight && i.visible)
                    if (!speed) return "missing"
                    speed.forceActiveFocus()
                    keys.keyClick(Qt.Key_Space)
                    keys.keyClick(Qt.Key_Down)
                    keys.keyClick(Qt.Key_Down)
                    keys.keyClick(Qt.Key_Return)
                    return speed.model.join(",")
                }
                const item = find(page, i => i.label === action ||
                    (i.label === "Playback position" && action.startsWith("seek")))
                if (!item) return "missing"
                if (!item.enabled || !item.visible) return "disabled"
                if (action === "seekStart") item.seek(0.5)
                else if (action === "seekEnd") item.released(null)
                else if (action === "seekPreview") keys.mouseMove(item, item.width / 2, 18)
                else if (action === "seekFine") keys.mouseDrag(item, 30, 18, 92, 0, Qt.LeftButton, Qt.ShiftModifier)
                else if (action === "seekKey") keys.keyClick(Qt.Key_Left)
                else item.activated()
                return ""
            }
        """))
        self.host = self.start("qs", "-n", "-p", shell)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

    def ipc(self, *args):
        return subprocess.run(["qs", "ipc", "--pid", str(self.host.pid), "call", "pleat", *args],
                              env=self.env, capture_output=True, text=True, timeout=3)

    def drive(self, action):
        result = self.ipc("drive", action)
        result.check_returncode()
        self.assertNotEqual(result.stdout.strip(), "missing", action)
        return result.stdout.strip()

    def player(self, name, state):
        return self.start(sys.executable, "-B", Path(__file__).with_name("mpris_player.py"), name, state)

    def expect(self, **fields):
        def matches():
            state = json.loads(self.ipc("status").stdout)
            media = state["widgets"][0]["media"]
            if all(media[k] == v for k, v in fields.items()):
                return state
        return self.wait_for(matches)

    def test_transport_and_seek_follow_current_track(self):
        self.assertFalse(self.expect(players=0)["widgets"][0]["visible"])
        music = self.player("Music", "Playing")
        before = self.expect(player="Music", title="Night Drive", artist="June Lake", playing=True, canSeek=True)
        self.drive("open")
        self.drive("Pause")
        self.expect(playing=False)
        self.drive("seekStart")
        self.drive("seekEnd")
        self.drive("seekStart")
        self.drive("Next track")
        after = self.expect(title="Another Longer Song.wav")
        self.assertEqual(before["layout"], after["layout"])
        self.drive("seekEnd")
        self.drive("Previous track")
        self.expect(title="Night Drive")
        self.drive("right")
        self.assertEqual(self.expect(playing=True)["popup"], "media")
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music Pause", "Music SetPosition /track/Night 120000000",
            "Music Next", "Music Previous", "Music Play",
        ])
        music.terminate()
        state = self.expect(players=0)
        self.assertFalse(state["widgets"][0]["visible"])
        self.assertIsNone(state["popup"])

    def test_compact_panel_shows_album_below_artist(self):
        self.player("Music", "Playing")
        self.expect(artist="June Lake", album="After Hours")
        self.drive("open")
        artist = float(self.drive("caption June Lake"))
        album = float(self.drive("caption After Hours"))
        self.assertGreater(album, artist)

    def test_track_update_preserves_focused_choice(self):
        self.player("Radio", "Paused")
        self.expect(player="Radio")
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("open")
        self.drive("players")
        self.assertEqual(self.drive("focus Radio"), "Radio")
        self.drive("Next track")
        self.expect(title="Another Longer Song.wav")
        self.drive("caption Another Longer Song.wav")
        self.drive("confirm")
        self.expect(player="Radio")

    def test_automatic_and_manual_player_selection(self):
        radio = self.player("Radio", "Paused")
        self.expect(player="Radio", canSeek=False)
        self.player("Music", "Playing")
        self.expect(player="Music", players=2)
        self.drive("open")
        self.drive("Pause")
        self.expect(player="Music", playing=False)
        self.drive("Play")
        self.expect(player="Music", playing=True)
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio", playing=False)
        self.drive("players")
        self.drive("choose Automatic")
        self.expect(player="Music", playing=True)
        self.drive("players")
        self.drive("choose Radio")
        self.expect(player="Radio", playing=False)
        self.assertEqual(self.drive("Next track"), "disabled")
        self.assertEqual(self.drive("seekStart"), "disabled")
        self.drive("right")
        self.expect(player="Radio", playing=True)
        self.assertEqual((self.home / "commands").read_text().splitlines(),
                         ["Music Pause", "Music Play", "Radio Play"])
        radio.terminate()
        self.assertEqual(self.expect(player="Music", players=1)["popup"], "media")

    def test_preview_fine_drag_and_keyboard_seek(self):
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        self.drive("seekPreview")
        self.drive("caption 2:00")
        self.assertFalse((self.home / "commands").exists())
        self.drive("seekFine")
        self.drive("seekKey")
        # The pointer travelled half the track. Shift scales the change to a tenth.
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music SetPosition /track/Night 107000000", "Music SetPosition /track/Night 102000000",
        ])

    def test_video_jumps_remaining_time_speed_and_raise(self):
        self.player("Chromium", "Paused")
        self.expect(player="Chromium")
        self.drive("open")
        self.drive("caption 1:01:34")
        self.drive("−11:41")
        self.drive("1:13:15")
        self.drive("Back 10 seconds")
        self.drive("Forward 10 seconds")
        self.assertEqual(self.drive("speed"), "0.75,1,1.25,1.5")
        self.drive("Open Chromium")
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Chromium SetPosition /track/How 3684000000", "Chromium SetPosition /track/How 3694000000",
            "Chromium Rate 1.5", "Chromium Raise",
        ])

    def test_shuffle_and_repeat(self):
        self.player("Music", "Paused")
        self.expect(player="Music")
        self.drive("open")
        for action in ("Shuffle", "Shuffle", "Repeat off", "Repeat all", "Repeat one"):
            self.drive(action)
        self.assertEqual((self.home / "commands").read_text().splitlines(), [
            "Music Shuffle True", "Music Shuffle False", "Music LoopStatus Playlist",
            "Music LoopStatus Track", "Music LoopStatus None",
        ])
