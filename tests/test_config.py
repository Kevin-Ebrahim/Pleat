import os
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from pleat_cli import DEFAULTS, load, snapshot, widgets


class ConfigTest(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.file = self.root / "pleat.yaml"
        (self.root / "widgets").mkdir()
        env = patch.dict(os.environ, XDG_STATE_HOME=tmp.name)
        env.start()
        self.addCleanup(env.stop)

    def test_shipped_layout_works_without_omarchy(self):
        config = load(DEFAULTS / "pleat.yaml")
        self.assertEqual(config["theme"]["font"], "monospace")
        self.assertEqual([w["id"] for w in config["widgets"]],
                         ["network", "night-light", "audio", "battery"])
        night = config["widgets"][1]
        self.assertEqual(night["source"], "command")
        self.assertEqual(night["status"], [*night["action"], "--status"])

    def test_local_widget_has_same_overrides_as_audio(self):
        (self.root / "widgets/reading.yaml").write_text(
            'icon: R\naction: [notify-send, "Reading time"]\n'
        )
        self.file.write_text("""
islands:
  - widgets: [audio, reading]
widgets:
  audio: {size: 16, color: "#ffb47f"}
  reading: {size: 16, color: "#ffb47f"}
""")
        audio, reading = load(self.file)["widgets"]
        self.assertEqual(reading["action"], ["notify-send", "Reading time"])
        for widget in [audio, reading]:
            self.assertEqual(widget["size"], 16)
            self.assertEqual(widget["color"], "#ffb47f")

    def test_local_definition_wins_and_keeps_order(self):
        (self.root / "widgets/night-light.yaml").write_text("icon: N\naction: [my-toggle]\n")
        self.file.write_text("islands: [{widgets: [battery, night-light]}]")
        battery, toggle = load(self.file)["widgets"]
        self.assertEqual(battery["source"], "battery")
        self.assertEqual(toggle["action"], ["my-toggle"])
        self.assertNotIn("status", toggle)

    def test_catalogue_includes_unplaced_widgets_without_running_them(self):
        self.file.write_text("islands: [{widgets: [audio]}]")
        marker = self.root / "ran"
        (self.root / "widgets/reading.yaml").write_text(
            f'icon: R\nstatus: [touch, "{marker}"]\naction: ["true"]'
        )
        (self.root / "widgets/broken.yaml").write_text("icon: [")
        entries = {entry["id"]: entry for entry in widgets(self.file)}
        self.assertEqual(entries["audio"]["settings"], load(self.file)["widgets"][0])
        self.assertTrue(entries["audio"]["placed"])
        self.assertFalse(entries["reading"]["placed"])
        self.assertIn("broken.yaml", entries["broken"]["error"])
        self.assertFalse(marker.exists())

    def test_shared_style_then_individual_override(self):
        (self.root / "widgets/reading.yaml").write_text('icon: R\nsize: 12\naction: ["true"]')
        self.file.write_text("""
defaults: {size: 18, opacity: 0.8}
islands: [{widgets: [reading, audio]}]
widgets:
  audio: {size: 20}
""")
        reading, audio = load(self.file)["widgets"]
        self.assertEqual((reading["size"], audio["size"]), (18, 20))
        self.assertEqual(reading["opacity"], audio["opacity"])
        self.assertEqual(reading["opacity"], 0.8)

    def test_duplicate_keys_and_invalid_opacity_never_publish_a_partial_config(self):
        for extra, message in [("defaults: {opacity: -1}", "opacity"),
                               ("defaults: {size: 18, size: 16}", "duplicate key")]:
            self.file.write_text(f"islands: [{{widgets: [audio]}}]\n{extra}")
            result = snapshot(self.file)
            self.assertIn(message, result["error"])
            self.assertNotIn("config", result)
            self.assertIn(str(self.file), result["watch"])

    def test_palette_and_explicit_override(self):
        theme = self.root / "omarchy/current/theme"
        theme.mkdir(parents=True)
        (theme / "colors.toml").write_text('background = "#121212"\naccent = "#ffff00"')
        self.file.write_text('islands: [{widgets: [network]}]\ntheme: {accent: "#abcdef"}')
        colors = load(self.file)["theme"]
        self.assertEqual(colors["paper"], "#121212")
        self.assertEqual(colors["accent"], "#abcdef")

    def test_invalid_layouts_and_command_strings_are_rejected(self):
        for names, reason in [("missing", "no definition"), ("audio, audio", "duplicate"),
                              ("../other", "invalid widget"), ("bad", "list of command arguments")]:
            with self.subTest(names=names):
                (self.root / "widgets/bad.yaml").write_text("icon: B\naction: echo hello")
                self.file.write_text(f"islands: [{{widgets: [{names}]}}]")
                with self.assertRaisesRegex(ValueError, reason):
                    load(self.file)

    def test_nested_overrides_preserve_other_controls_and_catalogue_settings(self):
        self.file.write_text("""
islands: [{widgets: [night-light, audio]}]
widgets:
  night-light:
    popup: {width: 360, height: 245}
    slider: {step: 250}
    interactions: {right: none, middle: popup}
  audio:
    popup: {duration: 0}
""")
        night, audio = load(self.file)["widgets"]
        self.assertEqual(night["popup"], {"width": 360, "height": 245, "duration": 285})
        self.assertEqual(night["slider"]["field"], "temperature")
        self.assertEqual(night["slider"]["step"], 250)
        self.assertEqual(night["interactions"], {
            "left": "action", "right": "none", "middle": "popup", "scroll": "adjust"
        })
        self.assertNotEqual(night["icon"], night["active_icon"])
        self.assertEqual(audio["popup"], {"width": 322, "duration": 0})
        self.assertEqual(widgets(self.file)[0]["settings"], night)

    def test_missing_panel_and_invalid_controls_are_rejected_before_publication(self):
        for name, override, message in [
            ("network", "interactions: {left: popup}", "interactions.left"),
            ("battery", "interactions: {scroll: adjust}", "interactions.scroll"),
            ("audio", "popup: {width: -1}", "popup.width"),
            ("audio", "popup: {duration: false}", "popup.duration"),
            ("night-light", "slider: {min: 5500}", "min < max"),
            ("night-light", "slider: {step: 0}", "positive step"),
            ("night-light", "slider: {set: [example]}", "{value}"),
            ("night-light", "slider: {colors: [blue]}", "colors"),
            ("night-light", "popup: {qml: missing.qml}", "missing popup"),
        ]:
            with self.subTest(override=override):
                self.file.write_text(f"islands: [{{widgets: [{name}]}}]\nwidgets:\n  {name}:\n    {override}")
                result = snapshot(self.file)
                self.assertIn(message, result["error"])
                self.assertNotIn("config", result)
        self.assertIn(str(self.root / "missing.qml"), result["watch"])

    def test_icon_paths_are_relative_to_each_yaml_file(self):
        (self.root / "widgets/reading.yaml").write_text(
            'icon: "./book #1.svg"\nactive_icon: ./open.png\naction: ["true"]'
        )
        self.file.write_text("""
islands: [{widgets: [reading]}]
widgets:
  reading: {icon: "./book #1.svg"}
""")
        original = self.root / "widgets/book #1.svg"
        override = self.root / "book #1.svg"
        active = self.root / "widgets/open.png"
        original.touch()
        active.touch()
        result = snapshot(self.file)
        self.assertIn(str(override), result["watch"])
        self.assertIn(str(original), result["watch"])
        spec = result["config"]["widgets"][0]
        self.assertEqual(spec["icon"], "./book #1.svg")
        self.assertEqual(len(spec["icons"]["icon"]), 1)
        self.assertTrue(spec["icons"]["active_icon"][0].startswith(active.as_uri() + "?v="))
        override.touch()
        icons = load(self.file)["widgets"][0]["icons"]["icon"]
        self.assertEqual([url.split("?")[0] for url in icons], [override.as_uri(), original.as_uri()])

    def test_icon_symlink_loop_keeps_the_widget_fallback(self):
        (self.root / "widgets/reading.yaml").write_text('icon: R\naction: ["true"]')
        (self.root / "loop.svg").symlink_to("loop.svg")
        self.file.write_text("""
islands: [{widgets: [reading]}]
widgets: {reading: {icon: "./loop.svg"}}
""")
        result = snapshot(self.file)
        self.assertEqual(result["config"]["widgets"][0]["icons"]["icon"], ["R"])

    def test_app_icon_honours_user_desktop_entry_and_absolute_icon_path(self):
        apps = self.root / "applications"
        apps.mkdir()
        asset = self.root / "user icon.svg"
        asset.touch()
        (apps / "reader.desktop").write_text(
            f"[Desktop Entry]\nExec=reader %u\nIcon={asset}\n[Desktop Action Read]\nIcon=other"
        )
        self.file.write_text("""
islands: [{widgets: [audio]}]
widgets: {audio: {icon: "app:reader.desktop"}}
""")
        with patch.dict(os.environ, XDG_DATA_HOME=str(self.root)):
            result = snapshot(self.file)
        self.assertIn(str(apps / "reader.desktop"), result["watch"])
        choices = result["config"]["widgets"][0]["icons"]["icon"]
        self.assertTrue(choices[0].startswith(asset.as_uri() + "?v="))
        self.assertEqual(choices[1], "app:reader")

    def test_nested_desktop_id_precedes_system_entry_and_decodes_icon(self):
        entry = self.root / "applications/my-vendor/tools/org.example.Reader.desktop"
        entry.parent.mkdir(parents=True)
        asset = self.root / "reader icon.svg"
        asset.touch()
        entry.write_text(f"[Desktop Entry]\nIcon={self.root}/reader\\sicon.svg\n")
        system = self.root / "system"
        other = system / "applications/my-vendor-tools-org.example.Reader.desktop"
        other.parent.mkdir(parents=True)
        other.write_text("[Desktop Entry]\nIcon=other")
        self.file.write_text("""
islands: [{widgets: [audio]}]
widgets: {audio: {icon: "app:my-vendor-tools-org.example.Reader"}}
""")
        with patch.dict(os.environ, XDG_DATA_HOME=str(self.root), XDG_DATA_DIRS=str(system)):
            result = snapshot(self.file)
        self.assertIn(str(entry), result["watch"])
        choices = result["config"]["widgets"][0]["icons"]["icon"]
        self.assertTrue(choices[0].startswith(asset.as_uri() + "?v="))

    def test_malformed_icon_references_are_configuration_errors(self):
        for value in (" ", "app:", "app:../broken", "https://example.org/icon.svg", "./broken.txt"):
            with self.subTest(value=value):
                self.file.write_text(f"islands: [{{widgets: [audio]}}]\nwidgets:\n  audio:\n    active_icon: '{value}'")
                self.assertIn("audio.active_icon", snapshot(self.file)["error"])

    def test_battery_popup_and_profile_command_follow_the_host(self):
        self.file.write_text("islands: [{widgets: [battery]}]")
        for installed, command in [(True, ["omarchy-powerprofiles-set", "autodetect"]),
                                   (False, ["powerprofilesctl", "set"])]:
            directory = self.root / str(installed)
            directory.mkdir()
            (directory / "python3").symlink_to(sys.executable)
            if installed:
                (directory / "omarchy-powerprofiles-set").symlink_to("/bin/true")
            with self.subTest(installed=installed), patch.dict(os.environ, PATH=str(directory)):
                battery = load(self.file)["widgets"][0]
                self.assertEqual(battery["profile_command"], command)
                self.assertEqual(battery["interactions"], {"left": "popup"})

    def test_selection_overrides_keep_the_command_and_validate_options(self):
        (self.root / "widgets/mode.yaml").write_text("""
icon: M
status: [mode, status]
selection:
  field: mode
  options: {quiet: Quiet, normal: Normal}
  set: [mode, set, "{value}"]
""")
        def override(fields):
            self.file.write_text("islands: [{widgets: [mode]}]\nwidgets:\n  mode:\n    selection: " + fields)
            widget = load(self.file)["widgets"][0]
            self.assertEqual(widget["interactions"], {"left": "popup"})
            return widget["selection"]

        choice = override("{label: Mode}")
        self.assertEqual(choice["set"], ["mode", "set", "{value}"])
        self.assertEqual(choice["options"]["quiet"], "Quiet")
        for invalid in ["{options: {}}", "{options: {q: 8}}", "{set: [mode, set]}", "{field: enabled}"]:
            with self.subTest(invalid=invalid), self.assertRaisesRegex(ValueError, "mode.selection"):
                override(invalid)

    def test_islands_scope_styles_and_preserve_custom_widget_ids(self):
        (self.root / "widgets/clock.yaml").write_text("icon: C\naction: [date]")
        self.file.write_text("""
bar:
  gap: 12
  radius: 10
  workspaces: {visible: false}
islands:
  - id: info
    position: center
    widgets: [bar.clock, clock]
    defaults: {size: 15}
  - id: controls
    position: left
    widgets: [network, audio]
    defaults: {size: 22, popup: {radius: 12}}
widgets:
  audio: {size: 20}
""")
        config = load(self.file)
        self.assertEqual([g["id"] for g in config["islands"]], ["info", "controls"])
        self.assertEqual(config["islands"][0]["style"]["radius"], 10)
        self.assertEqual([(w["id"], w["size"]) for w in config["widgets"]],
                         [("clock", 15), ("network", 22), ("audio", 20)])
        self.assertNotIn("popup", config["widgets"][1])
        self.assertEqual(config["widgets"][2]["popup"]["radius"], 12)

    def test_layout_rejects_conflicting_placements(self):
        for options, reason in [
            ("[{widgets: [audio]}, {widgets: [audio]}]", "duplicate widget"),
            ("[{widgets: [bar.clock, bar.clock]}]", "duplicate widget"),
            ("[{id: a, widgets: [audio]}, {id: a, widgets: [network]}]", "duplicate island"),
            ("[{shape: unknown, widgets: [audio]}]", "shape"),
            ("[{position: top, widgets: [audio]}]", "position"),
            ("[{widgets: []}]", "nonempty"),
            ("[{widgets: [bar.clock]}]\nbar: {clock: {visible: false}}", "hidden"),
            ("[]\nbar: {workspaces: {indicator: five}}", "indicator"),
            ("[]\nbar: {workspaces: {visible: false}, clock: {visible: false}}", "visible island"),
        ]:
            with self.subTest(options=options):
                self.file.write_text("islands: " + options)
                with self.assertRaisesRegex(ValueError, reason):
                    load(self.file)

    def test_clock_and_workspaces_can_run_without_status_providers(self):
        self.file.write_text("islands: []")
        config = load(self.file)
        self.assertEqual(config["widgets"], [])
        self.assertEqual([g["widgets"] for g in config["islands"]], [["bar.workspaces"], ["bar.clock"]])
