"""Exercise nested lists and overlay menus with the same input as a popup page."""

import json
import shutil
import subprocess

from .pleat_cli import ROOT, snapshot
from .sway import OffscreenTest


class PanelScrollTest(OffscreenTest):
    def test_lists_and_menus_follow_page_speed_and_live_changes(self):
        layout = self.home / "pleat.yaml"
        layout.write_text("trackpad_speed: 3\nislands: [{widgets: [audio]}]")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        for name in ("PanelSelector", "SearchList"):
            source = shell / "components" / f"{name}.qml"
            source.write_text(source.read_text().replace(
                "PanelScroll on contentY", "readonly property alias panelScroll: motion\nPanelScroll on contentY"
            ))
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell

ShellRoot {
    Window {
        TestCase { id: pointer; when: false }
        visible: true
        width: 400; height: 500
        PopupHost { id: hostItem; barScale: 1; edge: 0; origin: 200; maxHeight: 500 }
        PopupPage {
            width: 300; height: 350; selected: true; host: hostItem
            widget: WidgetState {
                id: provider
                spec: ({id: "test", trackpad_speed: 1.5})
                panel: controls
            }
        }
    }
    Component {
        id: controls
        Column {
            PanelSelector {
                id: selector
                tones: provider.tones
                width: 200; height: 34
                selectedIndex: 0
                model: Array.from({length: 12}, (_, i) => ({label: String(i), icon: "", fallback: ""}))
                textRole: "label"
                Component.onCompleted: Qt.callLater(popup.open)
            }
            SearchList {
                id: results
                width: 200; entries: selector.model
                hint: ""; emptyMessage: ""
                delegate: Item { width: 200; height: 38 }
            }
            Item { height: 400; width: 200 }
            Timer {
                interval: 250; running: true
                onTriggered: {
                    const list = results.children.find(item => item.panelScroll).panelScroll
                    const menu = selector.popup.contentItem.panelScroll
                    const views = [list.outer, list, menu]
                    for (const spec of [provider.spec, {id: "test"}]) {
                        provider.spec = spec
                        for (const motion of views) motion.scroll(-24, -2, Qt.ScrollUpdate)
                        console.log("RESULT", JSON.stringify(views.map(m => m.view.contentY - m.view.originY)))
                    }
                    pointer.mouseWheel(menu.view, 30, 30, 0, -120, Qt.NoButton)
                    selector.popup.close()
                    pointer.mouseWheel(list.view, 30, 30, 0, -120, Qt.NoButton)
                    console.log("RESULT", JSON.stringify(views.map(m => m.destination)))
                    Qt.quit()
                }
            }
        }
    }
}
""")
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotRegex(output, r"TypeError|ReferenceError|Binding loop|Unable to assign")
        offsets = [json.loads(line.split("RESULT ")[1]) for line in output.splitlines() if "RESULT " in line]
        self.assertEqual(offsets, [[3, 3, 3], [9, 9, 9], [9, 69, 69]], output)

    def test_keyboard_focus_remains_visible_under_pointer(self):
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: []")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout, self.env))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        device = shell / "widgets/audio/AudioDevice.qml"
        device.write_text(device.read_text().replace("node?.audio ?? null", "({volume: 0.5, muted: false})"))
        (shell / "shell.qml").write_text("""
import QtQuick
import QtTest
import Quickshell

ShellRoot {
    Window {
        visible: true
        width: 320; height: 160
        TestCase { id: keys; when: false }
        SliderTrack { id: slider; width: 300; label: "Level"; tones: Style; fraction: 0.5 }
        AudioChannel {
            id: audio; y: 50; width: 300
            channel: AudioDevice { output: true }
        }
        Timer {
            interval: 200; running: true
            onTriggered: {
                for (const track of [slider, audio.children.find(c => c.Accessible.role === Accessible.Slider)]) {
                    keys.mouseMove(track, 50, 12)
                    track.forceActiveFocus(Qt.TabFocusReason)
                    const ring = track.children.find(c => c instanceof FocusRing)
                    console.log("FOCUS", track.containsMouse, track.activeFocus, ring.visible)
                }
                Qt.quit()
            }
        }
    }
}
""")
        result = subprocess.run(["qs", "-n", "-p", shell], env=self.env, capture_output=True, text=True, timeout=5)
        output = result.stdout + result.stderr
        self.assertEqual(output.count("FOCUS true true true"), 2, output)
