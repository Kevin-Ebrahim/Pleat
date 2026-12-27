"""Drive real tray discovery, menus and pinning on a private session bus."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class TraySession(SwayTest):
    islands = "[{widgets: [tray]}]"
    options = ""

    def setUp(self):
        super().setUp()
        address = f"unix:path={self.home}/bus"
        self.env["DBUS_SESSION_BUS_ADDRESS"] = address
        self.start("dbus-daemon", "--session", "--nofork", "--address=" + address)
        self.wait_for((self.home / "bus").is_socket)
        layout = self.home / "pleat.yaml"
        layout.write_text(f"islands: {self.islands}\n" + self.options)
        self.env.update(PLEAT_SNAPSHOT=json.dumps(snapshot(layout)), PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        self.shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        source = self.shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", """
            id: panel; TestCase { id: keys; when: false }
            property Item savedPin: null
            property var heights: []
            property var widths: []
            property var origins: []
            property var frames: []
            FrameAnimation {
                running: side.visible && (side.fold !== 1 || side.currentPage?.panel?.progress !== 1)
                onTriggered: {
                    const view = side.currentPage?.panel
                    if (!view) return
                    const ink = view.children.filter(child => child.visible && (child instanceof GridView || child instanceof TrayMenu))
                    const content = side.viewport
                    const start = content.mapToItem(side, 0, 0)
                    const end = content.mapToItem(side, content.width, content.height)
                    panel.frames.push([side.fold, content.opacity, view.progress,
                        ink.reduce((sum, child) => sum + child.opacity, 0),
                        Math.min(start.x, start.y, side.width - end.x, side.height - end.y)])
                }
            }
            Connections {
                target: side
                function onOriginChanged() { if (side.opened) panel.origins.push(side.origin) }
                function onWidthChanged() {
                    if (side.opened && side.fold === 1)
                        panel.widths.push([side.width, side.viewport.width])
                }
                function onHeightChanged() { if (side.opened) panel.heights.push(side.height) }
            }
        """)
                          .replace('target: "pleat"', """
            target: "pleat"
            function drive(name: string, button: string): string {
                function find(parent, name) {
                    if (!parent.visible) return null
                    if (name === "custom" && parent.objectName === name) return parent
                    if (name === "divider" && parent.separator === true) return parent
                    if (parent instanceof PanelTitle && name === "heading " + parent.text) return parent
                    if (parent instanceof PanelHint && name === "tip" && parent.active) return parent
                    if (parent instanceof TrayIcon && name === "icon") return parent
                    if (parent instanceof Glyph && name === "mark " + parent.fallback) return parent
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
                if (name === "revision") return String(LiveConfig.revision)
                if (name === "scale") return String(bar.Window.window.devicePixelRatio)
                if (name === "status")
                    return JSON.stringify([tray.visible, tray.width, tray.provider.data, panel.popup.opened])
                if (name === "frame") {
                    const page = side.currentPage?.panel
                    return JSON.stringify({visible: side.visible, instant: side.instant, origin: side.origin,
                        fold: side.fold, width: side.width, height: side.height, progress: page?.progress,
                        settled: page && page.progress === 1 && page.implicitHeight === page.contentHeight,
                        hint: !!find(panel.contentItem, "tip")})
                }
                if (name === "origins") {
                    const history = panel.origins
                    panel.origins = []
                    return JSON.stringify(history)
                }
                if (name === "frames") {
                    const history = panel.frames
                    panel.frames = []
                    return JSON.stringify(history)
                }
                if (name === "widths") {
                    const history = panel.widths
                    panel.widths = []
                    return JSON.stringify(history)
                }
                if (name === "heights") {
                    const history = panel.heights
                    panel.heights = []
                    return JSON.stringify(history)
                }
                if (name === "key") {
                    if (button === "menu") keys.keyClick(Qt.Key_F10, Qt.ShiftModifier)
                    else keys.keyClick(Qt["Key_" + button])
                    return "ok"
                }
                if (name === "focus") return bar.Window.activeFocusItem?.name ?? bar.Window.activeFocusItem?.label ?? ""
                const target = name === "tray" || name === "timer" ? bar.findWidget(name) : find(panel.contentItem, name)
                if (button === "enabled") return String(target?.enabled)
                if (button === "description") return target?.Accessible.description ?? ""
                if (button === "hint") return target?.hint ?? ""
                if (button === "icon") return String(target && find(target, "icon")?.available)
                if (!target || (!target.enabled && name !== "divider")) return "waiting"
                if (button === "save") { panel.savedPin = target; return "ok" }
                if (button === "same") return String(panel.savedPin === target)
                if (button === "open") return String(target.menuOpen)
                if (button === "height") return String(target.height)
                if (button === "checked") return String(target.Accessible.checked)
                if (button.startsWith("mark ")) {
                    const mark = find(target, button)
                    return String(mark ? mark.mapToItem(target, mark.width / 2, 0).x / target.width : -1)
                }
                if (button === "tipWidth") return String(target.item?.width ?? 0)
                if (button === "offset") {
                    const page = side.currentPage.panel
                    return String(target.mapToItem(page, target.width / 2, 0).x - page.width / 2)
                }
                if (button === "center") return String(target.mapToItem(panel.contentItem, target.width / 2, 0).x)
                if (button === "hover") keys.mouseMove(target, target.width / 2, target.height / 2)
                else if (button === "press") keys.mousePress(target, target.width / 2, target.height / 2, Qt.RightButton)
                else if (button === "release") keys.mouseRelease(target, target.width / 2, target.height / 2, Qt.RightButton)
                else if (button !== "probe")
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

    def frame(self):
        return json.loads(self.ipc("frame"))

    def status(self):
        return json.loads(self.ipc("status"))

    def app(self, name, *args):
        return self.start(sys.executable, Path(__file__).with_name("tray_app.py"), name, *args)

    def action(self, command):
        log = self.home / "actions"
        self.wait_for(lambda: log.exists() and command in log.read_text())


class TrayTest(TraySession):
    options = "widgets: {tray: {popup: {duration: 0}}}"

    def test_grid_keyboard_menu_and_last_app_exit(self):
        one = self.app("Mail")
        self.wait_for(lambda: self.status()[0])
        two = self.app("Music")
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.click("tray")
        self.click("Mail", "probe")
        self.assertAlmostEqual(float(self.ipc("Mail", "offset")), -float(self.ipc("Music", "offset")))
        self.assertEqual(self.ipc("Music", "hint"), "")
        self.assertEqual(self.ipc("Mail", "hint"), "")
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

    def test_grid_keeps_targets_until_reopened(self):
        self.app("Mail")
        self.wait_for(lambda: self.status()[0])
        self.click("tray")
        self.click("Mail", "hover")
        center = self.ipc("Mail", "center")
        self.assertEqual(json.loads(self.ipc("frame"))["width"], 100)
        self.app("Files")
        self.click("Files", "probe")
        self.assertEqual(self.ipc("Mail", "center"), center)
        self.assertEqual(json.loads(self.ipc("frame"))["height"], 152)
        self.click("tray")
        self.wait_for(lambda: not json.loads(self.ipc("frame"))["visible"])
        self.click("tray")
        self.click("Mail", "probe")
        frame = json.loads(self.ipc("frame"))
        self.assertEqual((frame["width"], frame["height"]), (176, 88))
        self.click("Mail", "right")
        self.click("Mute", "probe")
        self.assertEqual(json.loads(self.ipc("frame"))["width"], 322)
        self.assertEqual(self.ipc("Mute", "height"), "34")
        self.assertGreater(float(self.ipc("Pin to bar", "offset")), 100)
        toggle = "Keep running after closing window"
        toggle_height = float(self.ipc(toggle, "height"))
        self.assertGreater(toggle_height, 34)
        self.assertGreater(float(self.ipc(toggle, "mark ✓")), 0.9)
        self.assertEqual(self.ipc(toggle, "checked"), "true")
        self.assertGreater(float(self.ipc("Quit", "mark ⇥")), 0.9)
        self.assertEqual(self.ipc("Mute", "mark ⇥"), "-1")
        self.click("divider", "hover")
        self.assertFalse(json.loads(self.ipc("frame"))["hint"])
        self.click("key", "Tab")
        self.click("key", "Tab")
        self.assertEqual(self.ipc("focus"), "Pin to bar")
        self.click("key", "Space")
        self.assertEqual(self.ipc("focus"), "Unpin from bar")
        self.assertEqual(self.ipc("Unpin from bar", "checked"), "true")
        self.click("key", "Return")
        self.assertEqual(self.ipc("Pin to bar", "checked"), "false")
        self.click("key", "Escape")
        self.assertEqual(json.loads(self.ipc("frame"))["width"], 176)
        self.assertEqual(self.ipc("focus"), "Mail")
        self.click("Mail", "right")
        self.click(toggle)
        self.wait_for(lambda: self.ipc(toggle, "mark ✓") == "-1")
        self.assertEqual(self.ipc(toggle, "checked"), "false")
        self.assertEqual(float(self.ipc(toggle, "height")), toggle_height)
        self.click(toggle)
        self.wait_for(lambda: float(self.ipc(toggle, "mark ✓")) > 0.9)
        self.click("Quit")
        self.wait_for(lambda: self.status()[2]["count"] == 1 and not self.status()[3])

    def test_grid_skips_vacant_slots_without_moving_neighbours(self):
        apps = {}
        for name in ("Mail", "Music", "Files"):
            apps[name] = self.app(name)
            self.wait_for(lambda: self.status()[2]["count"] == len(apps))
        self.click("tray")
        self.click("Mail", "probe")
        left, middle, right = sorted(apps, key=lambda name: float(self.ipc(name, "center")))
        self.click("key", "Tab")
        self.click("key", "Right")
        self.assertEqual(self.ipc("focus"), middle)
        center = self.ipc(right, "center")
        apps[middle].terminate()
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.assertEqual(self.ipc(right, "center"), center)
        self.click("key", "Home")
        self.assertEqual(self.ipc("focus"), left)
        self.click("key", "Right")
        self.assertEqual(self.ipc("focus"), right)
        self.click(right, "press")
        self.app("New app")
        self.wait_for(lambda: self.status()[2]["count"] == 3)
        self.assertEqual(self.ipc("focus"), right)
        self.click(right, "release")
        self.click("Pin to bar", "probe")
        self.click("key", "Escape")
        self.click("key", "Left")
        self.assertEqual(self.ipc("focus"), left)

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
        self.assertEqual(self.ipc("pin Work", "hint"), "Work\nConnected")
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
        self.click("pin Work", "save")
        self.click("Personal", "hover")
        center = self.ipc("Personal", "center")
        self.click("Pin to bar")
        self.assertEqual(self.ipc("Personal", "center"), center)
        self.assertEqual(self.status()[2]["pinned"], 2)
        self.assertEqual(self.ipc("pin Work", "same"), "true")
        self.click("pin Work", "right")
        self.assertEqual(self.ipc("pin Work", "open"), "true")
        center = self.ipc("Unpin from bar", "center")
        self.click("Unpin from bar")
        self.assertEqual(self.ipc("Pin to bar", "center"), center)
        self.click("pin Personal", "probe")
        self.assertEqual(self.status()[2]["pinned"], 1)

    def test_missing_fields_and_long_menu(self):
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))
        subprocess.run(["swaymsg", "-q", "output HEADLESS-1 scale 1.25"], env=self.env, timeout=3, check=True)
        self.wait_for(lambda: self.ipc("scale") == "1.25")
        self.app("Calendar")
        self.app("Mail")
        self.app("Sync")
        self.wait_for(lambda: self.status()[2]["count"] == 3)
        self.click("tray")
        self.click("Work calendar", "probe")
        self.assertEqual(self.ipc("Work calendar", "hint"), "Work calendar")
        self.assertEqual(self.ipc("Work calendar", "description"), "Sync paused & pending")
        self.wait_for(lambda: self.ipc("Mail", "icon") == "true")
        self.assertEqual(self.ipc("Work calendar", "icon"), "false")
        self.assertEqual(self.ipc("Sync", "icon"), "false")
        self.click("Sync", "right")
        self.wait_for(lambda: json.loads(self.ipc("frame"))["height"] == 60)
        self.click("key", "Escape")
        self.click("Work calendar", "right")
        self.click("Show settings", "probe")
        self.assertEqual(self.ipc("Unavailable action", "enabled"), "false")
        self.assertEqual(self.ipc("Event 103", "enabled"), "undefined")
        for label in ("Back", "Pin to bar", "Open"):
            self.click("key", "Tab")
            self.assertEqual(self.ipc("focus"), label)
        self.click("key", "Down")
        self.assertEqual(self.ipc("focus"), "Show settings")
        self.assertEqual(self.ipc("Show settings", "icon"), "false")
        self.click("key", "End")
        self.assertEqual(self.ipc("focus"), "Event 103")
        self.click("key", "Return")
        self.action("Calendar Event 103 clicked")

    def test_pin_menu_and_custom_grid_popup_have_separate_destinations(self):
        self.app("Signal")
        self.wait_for(lambda: self.status()[0])
        self.click("tray")
        self.click("Signal", "right")
        self.click("Pin to bar")
        self.wait_for(lambda: self.status()[2]["pinned"] == 1)
        self.click("Back")
        self.click("pin Signal", "right")
        self.click("Unpin from bar", "probe")
        (self.home / "Custom.qml").write_text(
            'import QtQuick\nItem { required property var widget; implicitHeight: 80; objectName: "custom" }')
        layout = self.home / "pleat.yaml"
        original = layout.read_text()
        layout.write_text(original.replace("duration: 0", "qml: Custom.qml"))
        self.wait_for(lambda: self.ipc("revision") == "2")
        self.click("Unpin from bar", "probe")
        self.click("tray")
        self.click("custom", "probe")
        self.wait_for(lambda: self.frame()["fold"] == 1)
        grid = self.frame()["origin"]
        self.click("pin Signal", "right")
        self.wait_for(lambda: self.frame()["settled"])
        pin = self.frame()["origin"]
        self.ipc("origins")
        self.click("Back")
        self.wait_for(lambda: self.frame()["settled"])
        origins = json.loads(self.ipc("origins"))
        self.assertTrue(any(pin < x < grid for x in origins), origins)
        self.assertGreaterEqual(min(origins), pin - 1, origins)
        self.assertAlmostEqual(self.frame()["origin"], grid)
        self.click("pin Signal", "right")
        self.click("Unpin from bar", "probe")
        layout.write_text(original)
        self.wait_for(lambda: self.ipc("revision") == "3")
        self.click("Unpin from bar", "probe")
        self.click("tray")
        self.wait_for(lambda: not self.status()[3])
        self.click("pin Signal", "right")
        self.click("Unpin from bar")
        self.wait_for(lambda: self.status()[2]["pinned"] == 0)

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
        self.assertEqual(self.ipc("Unpin from bar", "enabled"), "undefined")
        self.click("Details")
        self.action("Signal Event 3 clicked")
        self.click("Details", "probe")
        window = self.home / "details.qml"
        window.write_text("import Quickshell\nFloatingWindow { visible: true }\n")
        self.start("qs", "-n", "-p", window)
        self.wait_for(lambda: not self.status()[3])
        self.host.terminate()
        self.host.wait(5)
        self.launch()
        # The pin delegate can appear before the row has reserved its hit area.
        self.wait_for(lambda: self.status()[1] > width)
        self.click("pin Signal")
        self.action("Signal Activate")
        self.click("pin Signal", "right")
        self.click("Unpin from bar")
        self.assertEqual(self.status()[1:], [width, {"count": 1, "pinned": 0, "attention": False}, True])
        self.click("Back")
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


class TrayRedirectTest(TraySession):
    islands = "[{position: left, widgets: [timer]}, {position: right, widgets: [tray]}]"
    options = 'widgets: {timer: {interactions: {left: "popup:tray"}}}'

    def test_grid_navigation_keeps_the_trigger_until_a_pin_opens_its_own_menu(self):
        self.app("Mail")
        self.wait_for(lambda: self.status()[0])
        self.click("timer")
        self.wait_for(lambda: self.frame()["fold"] == 1)
        origin = self.frame()["origin"]
        tray = float(self.ipc("tray", "center"))
        self.assertLess(origin, tray)
        self.click("Mail", "right")
        self.click("Pin to bar", "probe")
        self.wait_for(lambda: self.frame()["settled"])
        self.assertAlmostEqual(self.frame()["origin"], origin)
        self.click("tray")
        self.click("Pin to bar", "probe")
        self.wait_for(lambda: self.frame()["settled"])
        self.assertAlmostEqual(self.frame()["origin"], tray)
        self.click("timer")
        self.click("Pin to bar")
        self.click("pin Mail", "probe")
        self.assertAlmostEqual(self.frame()["origin"], origin)
        self.click("Back")
        self.wait_for(lambda: self.frame()["settled"])
        self.assertAlmostEqual(self.frame()["origin"], origin)
        self.click("pin Mail", "right")
        self.click("Unpin from bar", "probe")
        self.wait_for(lambda: self.frame()["settled"])
        self.assertAlmostEqual(self.frame()["origin"], float(self.ipc("pin Mail", "center")))


class TrayMotionTest(TraySession):
    def assert_fold(self):
        frames = json.loads(self.ipc("frames"))
        insets = [inset for fold, opacity, _, _, inset in frames if 0 < fold < 1 and opacity > 0]
        self.assertTrue(insets, "Content should appear during the fold")
        self.assertGreaterEqual(min(insets), -0.01, "Content extends past the folding surface")

    def open_grid(self):
        self.click("tray")
        self.wait_for(lambda: self.frame()["fold"] == 1)

    def test_key_navigation_clears_hover_and_settles_immediately(self):
        self.app("Personal mailbox")
        self.wait_for(lambda: self.status()[0])
        self.app("Sonora")
        self.wait_for(lambda: self.status()[2]["count"] == 2)
        self.open_grid()
        self.click("key", "Tab")
        self.click("Sonora", "hover")
        self.assertFalse(self.frame()["hint"])
        self.assertEqual(self.ipc("Sonora", "description"), "Brian Eno - Always Returning")
        self.click("Personal mailbox", "hover")
        self.wait_for(lambda: self.frame()["hint"])
        self.click("key", "Right")
        self.assertEqual(self.ipc("focus"), "Sonora")
        self.assertFalse(self.frame()["hint"])
        self.click("key", "menu")
        self.assertEqual(self.frame()["progress"], 1)
        self.click("Mute", "probe")
        self.click("key", "Down")
        self.assertEqual(self.ipc("focus"), "Mute")
        self.click("key", "Down")
        self.assertEqual(self.ipc("focus"), "More")
        self.click("key", "Right")
        self.click("Details", "probe")
        self.click("key", "Down")
        self.assertEqual(self.ipc("focus"), "Details")
        self.click("key", "Left")
        self.assertEqual(self.ipc("focus"), "More")
        self.click("key", "Escape")
        self.click("key", "Return")
        self.action("Sonora Activate")
        self.assertTrue(self.frame()["instant"])

    def test_keyboard_menu_only_app_and_action_skip_motion(self):
        self.app("Files")
        self.wait_for(lambda: self.status()[0])
        self.open_grid()
        self.click("key", "Tab")
        self.click("key", "Return")
        self.assertEqual(self.frame()["progress"], 1)
        self.click("Mute", "probe")
        for _ in range(3):
            self.click("key", "Tab")
        self.assertEqual(self.ipc("focus"), "Mute")
        self.click("key", "Return")
        self.action("Files Event 1 clicked")
        unmute = "Unmute notifications for all shared folders"
        self.wait_for(lambda: self.ipc("focus") == unmute)
        self.assertEqual(self.ipc(unmute, "height"), "34")
        self.click("key", "Return")
        self.wait_for(lambda: self.ipc("focus") == "Mute")
        self.click("key", "Escape")
        self.assertEqual(self.ipc("focus"), "Files")
        self.click("key", "Escape")
        self.assertTrue(self.frame()["instant"])

    def test_pin_origin_hint_and_last_app_exit(self):
        name = "Dropbox · Northwind Industries · Production"
        app = self.app(name)
        self.wait_for(lambda: self.status()[0])
        self.open_grid()
        self.click(name, "hover")
        self.wait_for(lambda: self.frame()["hint"])
        self.assertGreater(float(self.ipc("tip", "tipWidth")), self.frame()["width"])
        self.assert_fold()
        self.click(name, "right")
        self.click("Mute", "probe")
        self.wait_for(lambda: self.frame()["settled"])
        self.assertFalse(self.frame()["hint"])
        self.click("Pin to bar")
        self.click("pin " + name, "probe")
        self.click("Unpin from bar", "probe")
        self.assertEqual(self.frame()["width"], 322)
        self.click("Back")
        self.wait_for(lambda: self.frame()["settled"])
        self.ipc("widths")
        self.click("pin " + name, "right")
        self.wait_for(lambda: self.frame()["settled"])
        widths = json.loads(self.ipc("widths"))
        expanding = [page for surface, page in widths if 100 < surface < 322]
        self.assertTrue(expanding)
        self.assertEqual(set(expanding), {322})
        frames = json.loads(self.ipc("frames"))
        switching = [ink for fold, _, progress, ink, _ in frames if fold == 1 and 0 < progress < 1]
        self.assertTrue(switching)
        self.assertGreaterEqual(min(switching), 0.99)
        self.click("pin " + name, "right")
        self.assertTrue(self.frame()["settled"])
        self.click("key", "Escape")
        self.click("tray")
        self.wait_for(lambda: not self.frame()["visible"])
        self.assert_fold()
        self.click("pin " + name, "hover")
        self.wait_for(lambda: self.frame()["hint"])
        center = float(self.ipc("pin " + name, "center"))
        self.click("pin " + name, "right")
        opening = self.frame()
        self.assertAlmostEqual(opening["origin"], center)
        self.wait_for(lambda: self.frame()["fold"] == 1)
        self.assert_fold()
        self.assertFalse(self.frame()["hint"])
        self.click("heading " + name, "hover")
        self.wait_for(lambda: self.frame()["hint"])
        app.terminate()
        self.wait_for(lambda: not self.status()[0])
        self.assertFalse(self.frame()["visible"])

    def test_delayed_menu_resizes_once_from_the_grid(self):
        for name in ("Files", "Mail", "Music", "Signal", "Calendar"):
            self.app(name)
        self.wait_for(lambda: self.status()[2]["count"] == 5)
        self.open_grid()
        self.assertEqual(self.frame()["width"], 328)
        initial = self.frame()["height"]
        self.ipc("heights")
        self.click("Work calendar", "right")
        self.click("Open", "probe")
        self.wait_for(lambda: self.frame()["height"] > initial and self.frame()["settled"])
        heights = json.loads(self.ipc("heights"))
        self.assertEqual(heights, sorted(heights))
        self.assertGreaterEqual(min(heights), initial)
        self.assertTrue(any(initial < h < heights[-1] for h in heights))
