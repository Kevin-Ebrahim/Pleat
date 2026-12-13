import os
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from native.config import DEFAULTS, load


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
