"""Drive real tray discovery, menus and pinning on a private session bus."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class TrayTest(SwayTest):
    def setUp(self):
        super().setUp()
        address = f"unix:path={self.home}/bus"
        self.env["DBUS_SESSION_BUS_ADDRESS"] = address
        self.start("dbus-daemon", "--session", "--nofork", "--address=" + address)
        self.wait_for((self.home / "bus").is_socket)
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [tray]}]\nwidgets: {tray: {popup: {duration: 0}}}")
        self.env.update(PLEAT_SNAPSHOT=json.dumps(snapshot(layout)), PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        self.shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = self.shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(name: string, button: string): string {
                function find(parent, name) {
                    if (!parent.visible) return null
                    if (parent instanceof TrayIcon && name === "icon") return parent
                    if (parent instanceof TrayButton && name === (parent.inBar ? "pin " : "") + parent.name)
                        return parent
                    if (parent instanceof PanelButton && parent.label === name) return parent
                    for (const child of parent.children) {
                        const result = find(child, name)
                        if (result) return result
                    }
                    return null
                }
                const tray = bar.findWidget("tray")
                if (name === "status")
                    return JSON.stringify([tray.visible, tray.width, tray.provider.data, panel.popup.opened])
                if (name === "key") {
                    if (button === "menu") keys.keyClick(Qt.Key_F10, Qt.ShiftModifier)
                    else keys.keyClick(Qt["Key_" + button])
                    return "ok"
                }
                if (name === "focus") return bar.Window.activeFocusItem?.name ?? bar.Window.activeFocusItem?.label ?? ""
                const target = name === "tray" ? tray : find(panel.contentItem, name)
                if (button === "enabled") return String(target?.enabled)
                if (button === "hint") return target?.hint ?? ""
                if (button === "icon") return String(target && find(target, "icon")?.available)
                if (!target || !target.enabled) return "waiting"
                if (button !== "probe")
                    keys.mouseClick(target, name === "tray" ? target.iconCenter : target.width / 2,
                        target.height / 2, button === "right" ? Qt.RightButton :
                        button === "middle" ? Qt.MiddleButton : Qt.LeftButton)
                return "ok"
            }
        """))
        self.launch()

    def launch(self):
        self.host = self.start("qs", "-n", "-p", self.shell)
        self.wait_for(lambda: self.ipc("status").startswith("["))

    def ipc(self, name, button="left"):
        result = subprocess.run(["qs", "ipc", "--pid", str(self.host.pid), "call", "pleat",
                                 "drive", name, button], env=self.env, text=True, capture_output=True, timeout=8)
        return result.stdout.strip()

    def click(self, name, button="left"):
        self.wait_for(lambda: self.ipc(name, button) == "ok")

    def status(self):
        return json.loads(self.ipc("status"))

    def app(self, name, *args):
        return self.start(sys.executable, Path(__file__).with_name("tray_app.py"), name, *args)

    def action(self, command):
        log = self.home / "actions"
        self.wait_for(lambda: log.exists() and command in log.read_text())

    def test_grid_keyboard_menu_and_last_app_exit(self):
        one = self.app("Mail")
        self.wait_for(lambda: self.status()[0])
        two = self.app("Music")
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.click("tray")
        self.click("Mail", "probe")
        self.click("key", "Tab")
        self.assertEqual(self.ipc("focus"), "Mail")
        self.click("key", "Right")
        self.assertEqual(self.ipc("focus"), "Music")
        self.click("key", "menu")
        self.click("Pin to bar", "probe")
        self.click("key", "Escape")
        self.assertEqual(self.ipc("focus"), "Music")
        self.click("key", "Return")
        self.action("Music Activate")
        self.click("tray")
        self.click("Mail", "probe")
        two.terminate()
        one.terminate()
        self.wait_for(lambda: not self.status()[0] and not self.status()[3])

    def test_pin_only_selected_account(self):
        self.app("Personal", "dropbox")
        self.wait_for(lambda: self.status()[0])
        work = self.app("Work", "dropbox")
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.click("tray")
        self.click("Work", "right")
        self.click("Pin to bar")
        self.click("pin Work", "probe")
        self.assertEqual(self.status()[2]["pinned"], 1)
        work.terminate()
        self.wait_for(lambda: self.status()[2]["count"] == 1)
        self.assertEqual(self.status()[2]["pinned"], 0)
        self.host.terminate()
        self.host.wait(5)
        self.launch()
        self.app("Work", "dropbox")
        self.click("pin Work", "probe")
        self.assertEqual(self.status()[2]["pinned"], 1)
        self.click("tray")
        self.click("Personal", "right")
        self.click("Pin to bar")
        self.assertEqual(self.status()[2]["pinned"], 2)
        self.click("pin Work", "right")
        self.click("Unpin from bar")
        self.click("pin Personal", "probe")
        self.assertEqual(self.status()[2]["pinned"], 1)

    def test_missing_fields_and_long_menu(self):
        self.app("Calendar")
        self.app("Mail")
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.click("tray")
        self.click("Work calendar", "probe")
        self.assertEqual(self.ipc("Work calendar", "hint"), "Work calendar\nSync paused & pending")
        self.wait_for(lambda: self.ipc("Mail", "icon") == "true")
        self.assertEqual(self.ipc("Work calendar", "icon"), "false")
        self.click("Work calendar", "right")
        self.click("Show settings", "probe")
        self.assertEqual(self.ipc("Unavailable action", "enabled"), "false")
        self.assertEqual(self.ipc("Event 103", "enabled"), "undefined")
        for label in ("Back", "Pin to bar", "Open"):
            self.click("key", "Tab")
            self.assertEqual(self.ipc("focus"), label)
        self.click("key", "Down")
        self.assertEqual(self.ipc("focus"), "Show settings")
        self.click("key", "End")
        self.assertEqual(self.ipc("focus"), "Event 103")
        self.click("key", "Return")
        self.action("Calendar Event 103 clicked")

    def test_pin_across_restart_and_use_app_menus(self):
        self.assertFalse(self.status()[0])
        signal = self.app("Signal")
        self.wait_for(lambda: self.status()[0])
        _, width, data, _ = self.status()
        self.assertEqual(data, {"count": 1, "pinned": 0, "attention": True})
        self.click("tray")
        self.click("Signal", "right")
        self.click("Pin to bar")
        self.wait_for(lambda: self.status()[1] > width)
        self.assertFalse(self.status()[2]["attention"])
        self.click("pin Signal", "middle")
        self.action("Signal SecondaryActivate")
        self.click("pin Signal", "right")
        self.click("More")
        self.click("Details")
        self.action("Signal Event 3 clicked")
        self.wait_for(lambda: not self.status()[3])
        self.host.terminate()
        self.host.wait(5)
        self.launch()
        self.click("pin Signal")
        self.action("Signal Activate")
        self.click("pin Signal", "right")
        self.click("Unpin from bar")
        self.assertEqual(self.status()[1:], [width, {"count": 1, "pinned": 0, "attention": False}, True])
        self.app("Files")
        self.click("Files")
        self.click("Mute", "probe")
        self.click("key", "Escape")
        self.click("Files", "probe")
        self.click("Signal", "right")
        signal.terminate()
        self.wait_for(lambda: self.status()[2]["count"] == 1)
        self.click("Files")
        self.click("Mute")
        self.action("Files Event 1 clicked")
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign|WARN.*\b(?:qml|js)\b")
