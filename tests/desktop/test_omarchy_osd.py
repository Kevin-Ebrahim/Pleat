"""Exercise the user plugin and a separate Pleat instance on a private display."""

import json
import shutil
import subprocess

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class OmarchyOsdTest(SwayTest):
    def setUp(self):
        super().setUp()
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        self.env["OMARCHY_PATH"] = str(self.home / "omarchy")
        self.plugin = self.home / ".config/omarchy/plugins/pleat.osd"
        self.enabled = self.home / "enabled"
        helper = self.home / "omarchy-shell"
        helper.write_text("""#!/bin/sh
cd "$HOME" || exit 1
case "$2" in
    ping)
        [ "$1" = pleat.osd ] && [ -f enabled ] && [ ! -f broken ] || exit 1
        echo ok ;;
    listPlugins)
        stock=true
        enabled=false
        if [ -f enabled ]; then stock=false; enabled=true; fi
        printf '[{"id":"omarchy.osd","firstParty":true,"enabled":%s,"clonedFrom":""}' "$stock"
        if [ -f registered ]; then
            printf ',{"id":"pleat.osd","firstParty":false,"enabled":%s,"clonedFrom":"omarchy.osd"}' "$enabled"
        fi
        echo ']' ;;
    rescanPlugins|reloadPlugins)
        if [ -f .config/omarchy/plugins/pleat.osd/manifest.json ]; then touch registered; else rm -f registered; fi ;;
    setPluginEnabled)
        [ "$3" = pleat.osd ] && [ -f registered ] || exit 1
        if [ "$4" = true ]; then touch enabled; else rm -f enabled; fi
        if [ -f "timeout-$4" ]; then
            rm "timeout-$4"
            echo "omarchy-shell is not responding" >&2
            exit 1
        fi
        echo ok ;;
    *) exit 1 ;;
esac
""")
        helper.chmod(0o755)
        self.cli = self.home / "pleat"
        binary = ROOT / "target/release/pleat"
        shutil.copy2(binary if binary.exists() else ROOT / "pleat", self.cli)
        self.prepare_stock(self.home / "omarchy/shell/plugins/osd")
        self.ui = shutil.copytree(ROOT / "ui", self.home / "ui")

    def manage(self, operation, success=True):
        result = subprocess.run([self.cli, "integration", operation, "omarchy-osd"],
                                env=self.env, capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode == 0, success, result)
        return result

    def test_failed_panel_load_restores_omarchy(self):
        (self.home / "timeout-false").touch()
        (self.home / "broken").touch()
        result = self.manage("enable", False)
        self.assertIn("could not load pleat.osd", result.stderr)
        self.assertFalse(self.enabled.exists())
        self.assertFalse((self.home / "timeout-false").exists())
        self.manage("disable")

    def test_switch_and_restore_only_our_plugin(self):
        (self.home / "timeout-true").touch()
        self.manage("enable")
        self.assertFalse((self.home / "timeout-true").exists())
        self.manage("enable")
        self.assertTrue(self.enabled.exists())
        panel = self.plugin / "PleatOsd.qml"
        original = panel.read_text()
        panel.write_text("local edits")
        self.manage("enable", False)
        self.manage("disable", False)
        self.assertEqual(panel.read_text(), "local edits")
        panel.write_text(original)
        self.manage("disable")
        self.manage("disable")
        self.assertFalse(self.enabled.exists())
        self.assertFalse(self.plugin.exists())

    def prepare_stock(self, stock):
        stock.mkdir(parents=True)
        (stock / "Osd.qml").write_text("""
import QtQuick
Item {
    property bool opened: false
    property string iconKey
    property int value
    function show(icon, message, level, max, progress, duration) {
        opened = true
        iconKey = icon
        value = Number(level)
    }
}
""")

    def start_osd(self):
        shell = self.home / "omarchy/shell"
        (shell / "shell.qml").write_text("""
import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
    id: shell
    readonly property var osd: plugin.item
    Loader {
        id: plugin
        source: "file://" + Quickshell.env("HOME") + "/.config/omarchy/plugins/pleat.osd/PleatOsd.qml"
    }
    IpcHandler {
        target: "probe"
        function send(payload: string): void {
            for (const p of JSON.parse(payload).events) shell.osd.open(JSON.stringify(p))
        }
        function state(): string {
            const osd = shell.osd
            if (!osd || osd.sending || osd.pending) return "busy"
            return osd.opened ? osd.iconKey + ":" + osd.value : "closed"
        }
    }
}
""")
        return self.start("qs", "-n", "-p", shell)

    def test_route_only_supported_meters_and_fall_back_when_bar_stops(self):
        self.manage("enable")
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [media], feedback: [audio]}
  - widgets: [audio, media]
""")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        source = self.ui / "shell.qml"
        source.write_text(source.read_text().replace('target: "pleat"', """
            target: "pleat"
            function meter(): string {
                const m = bar.islandFeedback
                if (m.status) {
                    const row = m.meter.children.find(i => i instanceof Row)
                    const labels = row.children.filter(i => i instanceof Text && i.visible)
                    return JSON.stringify([m.meter.visible, m.clock.label.opacity, labels.map(i => i.text).join(" ")])
                }
                return JSON.stringify([m.showing, m.level, m.muted])
            }
"""))
        osd = self.start_osd()

        def call(host, *args):
            result = subprocess.run(["qs", "ipc", "--pid", str(host.pid), "call", *args],
                                    env=self.env, capture_output=True, text=True, timeout=3)
            return result.stdout.strip() if result.returncode == 0 else None

        def send(expected, *events):
            payload = json.dumps({"events": [e if isinstance(e, dict) else dict(icon=e[0], value=str(e[1]))
                                             for e in events]})
            self.assertEqual(call(osd, "probe", "send", payload), "")
            self.wait_for(lambda: call(osd, "probe", "state") == expected)

        self.wait_for(lambda: call(osd, "probe", "state") == "closed")
        self.assertEqual(call(osd, "pleat.osd", "ping"), "ok")
        muted = dict(icon="microphone-muted", message="Microphone muted", value="")
        live = dict(icon="microphone", message="Microphone on", value="")
        send("microphone-muted:0", muted)
        send("volume-high:19", ("volume-high", 19))
        bar = self.start("qs", "-n", "-p", self.ui)
        self.wait_for(lambda: call(bar, "pleat", "meter"))
        send("closed", ("volume-high", 22), ("volume-high", 23), ("volume-muted", 24))
        self.assertEqual(json.loads(call(bar, "pleat", "meter")), [True, 24, True])
        for event, label in ((muted, "Mic muted"), (live, "Mic on")):
            send("closed", event)
            self.wait_for(lambda: json.loads(call(bar, "pleat", "meter")) == [True, 0, label])
        self.wait_for(lambda: json.loads(call(bar, "pleat", "meter")) == [False, 1, ""])
        send("microphone-off:0", dict(icon="microphone-off", message="No microphone", value=""))
        send("closed", ("volume-muted", 0))
        self.assertEqual(json.loads(call(bar, "pleat", "meter")), [True, 0, False])
        send("brightness:67", ("brightness", 67))
        send("keyboard:42", ("brightness", 12), ("keyboard", 42))
        send("microphone-muted:50", ("microphone-muted", 50))
        other = shutil.copytree(self.ui, self.home / "other checkout/ui")
        newer = self.start("qs", "-n", "-p", other)
        self.wait_for(lambda: call(newer, "pleat", "meter"))
        source.write_text(source.read_text().replace("function meter()", "function reloaded()"))
        self.wait_for(lambda: call(bar, "pleat", "reloaded"))
        send("closed", ("volume-high", 61))
        self.assertEqual(json.loads(call(newer, "pleat", "meter")), [True, 61, False])
        newer.terminate()
        newer.wait(3)
        send("volume-high:37", ("volume-high", 37))
