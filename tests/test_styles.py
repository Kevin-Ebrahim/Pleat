import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from native.config import DEFAULTS, layout, load, snapshot


class StyleTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, XDG_STATE_HOME=str(self.root)))
        self.file = self.root / "pleat.yaml"
        (self.root / "widgets").mkdir()

    def test_presets_states_and_panel_fields_follow_the_same_cascade(self):
        (self.root / "widgets/light.yaml").write_text("""
icon: L
size: 14
color: red
states: {open: {border_width: 1}}
popup: {width: 300, radius: 8, duration: 220}
""")
        self.file.write_text("""
theme:
  palette: {peach: "#ffbb88"}
styles:
  quiet:
    size: 16
    color: muted
    states: {open: {color: paper, background: accent}}
    popup: {radius: 13, accent: peach}
defaults: {style: quiet, size: 17}
islands:
  - widgets: [light, network]
    defaults:
      size: 19
      states: {open: {background: blue}}
      popup: {width: 350}
widgets:
  light:
    color: peach
    states: {open: {color: ink}}
    popup: {radius: 16}
""")
        config = load(self.file)
        theme = config["theme"]
        light, network = config["widgets"]
        self.assertEqual((light["size"], light["color"]), (19, "#ffbb88"))
        self.assertEqual(light["states"]["open"], {"color": theme["ink"], "border_width": 1,
                                                   "background": theme["palette"]["blue"]})
        self.assertEqual(light["popup"], {"width": 350, "duration": 220, "radius": 16, "accent": "#ffbb88"})
        self.assertNotIn("popup", network)
        self.assertEqual(network["interactions"], {})
        _, ids, catalog = layout(self.file, set())
        entries = {w["id"]: w["settings"] for w in catalog.describe(ids)}
        self.assertEqual(entries["light"], light)
        self.assertEqual(entries["audio"]["size"], 17)  # unplaced, outside the island

    def test_surface_inheritance_and_omarchy_palette(self):
        palette = self.root / "omarchy/current/theme/colors.toml"
        palette.parent.mkdir(parents=True)
        palette.write_text('orange = "#ad8056"\naccent = "#ffff00"')
        self.file.write_text("""
bar:
  height: 42
  radius: 16
  background: [orange, accent]
  clock: {radius: 10, letter_spacing: 1.25}
islands: [{widgets: [audio], gap: 8, background: transparent}]
""")
        result = snapshot(self.file)
        self.assertIn(str(palette), result["watch"])
        config = result["config"]
        self.assertEqual(config["bar"]["workspaces"]["background"], ["#ad8056", "#ffff00"])
        self.assertEqual(config["bar"]["clock"]["radius"], 10)
        self.assertEqual(config["islands"][-1]["style"], {"radius": 16, "gap": 8, "background": "#00000000"})

    @unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
    def test_workspace_positions_survive_a_change_in_font_weight(self):
        self.file.write_text("""
islands: [{widgets: [audio]}]
bar:
  workspaces: {font: Adwaita Sans, font_size: 22, letter_spacing: 3}
""")
        shell = shutil.copytree(DEFAULTS.parent / "native", self.root / "native")
        (shell / "shell.qml").write_text("""
import QtQuick
import Quickshell

ShellRoot {
    Window {
        visible: true
        width: 500; height: 60
        Workspaces {
            id: strip
            property int activeId: 11
            monitor: ({activeWorkspace: {id: activeId}})
        }
        Timer {
            interval: 60; running: true; repeat: true
            onTriggered: {
                const chips = strip.children[0].children.filter(item => item.modelData > 0)
                console.log("POSITIONS", JSON.stringify(chips.map(item => [item.x, item.width])))
                if (strip.activeId === 11) strip.activeId = 12
                else Qt.quit()
            }
        }
    }
}
""")
        env = dict(HOME=str(self.root), XDG_RUNTIME_DIR=str(self.root), QT_QPA_PLATFORM="offscreen",
                   PATH=os.environ["PATH"], LANG="C.UTF-8", PLEAT_SNAPSHOT=json.dumps(snapshot(self.file)))
        result = subprocess.run(["qs", "-n", "-p", shell], env=env, capture_output=True, text=True, timeout=6)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        before, after = [json.loads(line.split("POSITIONS ")[1])
                         for line in output.splitlines() if "POSITIONS " in line]
        self.assertEqual(len(before), 5)
        self.assertEqual(before, after)

    def test_bad_styles_never_publish_a_partial_layout(self):
        for extra, reason in [
            ("theme: {palette: {paper: '#112233'}}", "reserved"),
            ("bar: {height: true}", "bar.height"),
            ("bar: {clock: {font_weight: 1100}}", "font_weight"),
            ("styles: {broken: {background: [ink]}}", "gradient"),
            ("defaults: {style: missing}", "unknown style"),
            ("defaults: {color: missing}", "unknown color"),
            ("defaults: {states: {hover: {padding: 10}}}", "padding"),
            ("defaults: {states: {wrong: {opacity: 0}}}", "wrong"),
            ("defaults: {popup: {duration: -1}}", "duration"),
            ("defaults: {popup: {qml: Bad.qml}}", "qml"),
            ("defaults: {rules: [{when: {x: {lt: true}}, set: {color: ink}}]}", "number"),
            ("defaults: {rules: [{when: {x: 0}, set: {size: 22}}]}", "size"),
        ]:
            with self.subTest(extra=extra):
                self.file.write_text("islands: [{widgets: [audio]}]\n" + extra)
                result = snapshot(self.file)
                self.assertNotIn("config", result)
                self.assertIn(reason, result["error"])
