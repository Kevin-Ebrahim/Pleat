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
        shell = shutil.copytree(ROOT / "native", self.home / "native")
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const button = bar.findWidget("media")
                if (action === "right") { button.click("right"); return "" }
                if (action === "open") { button.click("left"); return "" }
                const label = action.replace(/^(focus|caption) /, "")
                function find(item) {
                    if (item.description === action || item.choose && item.label === label
                        || item.visible && item.text === label && action.startsWith("caption ")
                        || item.choose && item.focus && action === "confirm"
                        || item.label === "Playback position" && action.startsWith("seek")
                        || item.toggle && action === "players") return item
                    for (const child of item.children) {
                        const result = find(child)
                        if (result) return result
                    }
                }
                const item = find(button.page.item)
                if (!item) return "missing"
                if (!item.enabled) return "disabled"
                if (action.startsWith("caption ")) return String(item.mapToItem(button.page.item, 0, 0).y)
                if (action.startsWith("focus ")) { item.forceActiveFocus(); return "" }
                if (action === "players") item.toggle()
                else if (action === "seekStart") item.seek(0.5)
                else if (action === "seekEnd") item.released(null)
                else if (item.choose) item.choose()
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
        self.drive("focus Radio · Live")
        self.drive("Next track")
        self.expect(title="Another Longer Song.wav")
        self.drive("caption Music · Another Longer Song.wav")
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
        self.drive("Radio · Live")
        self.expect(player="Radio", playing=False)
        self.drive("players")
        self.drive("Automatic")
        self.expect(player="Music", playing=True)
        self.drive("players")
        self.drive("Radio · Live")
        self.expect(player="Radio", playing=False)
        self.assertEqual(self.drive("Next track"), "disabled")
        self.assertEqual(self.drive("seekStart"), "disabled")
        self.drive("right")
        self.expect(player="Radio", playing=True)
        self.assertEqual((self.home / "commands").read_text().splitlines(),
                         ["Music Pause", "Music Play", "Radio Play"])
        radio.terminate()
        self.assertEqual(self.expect(player="Music", players=1)["popup"], "media")
