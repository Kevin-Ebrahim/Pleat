"""Run the same inputs through the editor schemas and the checkout CLI."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import fastjsonschema


BINARY = Path(sys.argv.pop(1)).resolve()
SYSTEM = {"id": "system", "widgets": ["audio"]}


class Conformance(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.validate = {
            kind: fastjsonschema.compile(json.loads(subprocess.check_output([BINARY, "schema", kind])))
            for kind in ("layout", "fragment", "widget")
        }

    def check(self, kind, document, valid, *, runtime=None, base=None, completion=None, profile=None):
        with self.subTest(kind=kind, document=document), tempfile.TemporaryDirectory() as tmp:
            try:
                self.validate[kind](document)
            except fastjsonschema.JsonSchemaValueException as error:
                self.assertFalse(valid, str(error))
            else:
                self.assertTrue(valid, "schema accepted invalid input")

            root = Path(tmp)
            (root / "base.yaml").write_text(json.dumps(base or {"islands": [SYSTEM]}))
            layout = document
            if kind == "fragment":
                (root / "fragment.yaml").write_text(json.dumps(document))
                layout = {"imports": ["base.yaml", "fragment.yaml"], **(completion or {})}
            elif kind == "widget":
                (root / "widgets").mkdir()
                (root / "widgets/Panel.qml").write_text("import QtQuick\nItem {}\n")
                (root / "widgets/example.yaml").write_text(json.dumps(document))
                layout = {"islands": [{"widgets": ["example"]}]}
            path = root / "pleat.yaml"
            path.write_text(json.dumps(layout))
            env = os.environ.copy()
            if profile is None:
                env.pop("PLEAT_PROFILE", None)
            else:
                env["PLEAT_PROFILE"] = profile
            env["XDG_STATE_HOME"] = tmp
            result = subprocess.run(
                [BINARY, "check", "--json", "--config", path],
                env=env,
                capture_output=True, text=True,
            )
            expected = valid if runtime is None else runtime
            self.assertEqual(result.returncode, 0 if expected else 1, result.stdout + result.stderr)
            self.assertEqual("config" in json.loads(result.stdout), expected)

    def test_profiles_and_machine_names(self):
        profiles = {"laptop": "base.yaml"}
        self.check("layout", {"profiles": profiles}, True, profile="laptop")
        self.check("layout", {"profiles": {}}, False)
        for path in ("https://example.org/layout.yaml", " \t ", "bad\0path"):
            self.check("layout", {"islands": [], "profiles": {"laptop": path}}, False)
        for host, valid in [("a", True), ("my-host", True), (" host", False), ("host ", False)]:
            self.check("layout", {"islands": [], "profiles": profiles, "machines": {host: "laptop"}}, valid)

    def test_partial_fragments_and_definitions(self):
        self.check("layout", {"defaults": {"size": 16}}, False)
        self.check("fragment", {"defaults": {"size": 16}}, True)
        self.check("fragment", {"bar": {"height": 65}}, False)
        self.check("fragment", {"widgets": {"unplaced": {"size": False}}}, False)
        self.check("fragment", {"bar": {"background": ["red"]}}, False)
        self.check("fragment", {"defaults": {"popup": {"qml": "Panel.qml"}}}, False)
        self.check("widget", {"icon": "L", "popup": {"qml": "Panel.qml"}}, True)
        self.check("widget", {"icon": "L", "popup": {"qml": False}}, False)
        self.check("widget", {"source": "audio"}, True)
        self.check("widget", {"source": "night-light"}, True, runtime=False)
        self.check("widget", {"source": "audio", "unknown": True}, False)
        self.check("fragment", {"widgets": {"audio": {"unknown": True}}}, False)
        self.check("fragment", {"profiles": {"desk": "base.yaml"}}, False)
        self.check("fragment", {"machines": {"host": "desk"}}, False)
        for width, height, valid in [(240, 900, True), (239, 900, False), (240, 901, False)]:
            popup = {"popup": {"width": width, "height": height}}
            self.check("layout", {"islands": [SYSTEM], "defaults": popup}, valid)
            self.check("widget", {"source": "audio", **popup}, valid)

        # Only a fragment can inherit the other half of a location.
        partial = {"widgets": {"weather": {"location": {"latitude": -26.2}}}}
        self.check("layout", {"islands": [{"widgets": ["weather"]}], **partial}, False)
        self.check("fragment", partial, True, base={
            "islands": [{"widgets": ["weather"]}],
            "widgets": {"weather": {"location": {"latitude": 0, "longitude": 28.04}}},
        })
        for metrics, valid in ((["cpu", "gpu"], True), (["disk"], False), ([], False), (["ram", "ram"], False)):
            self.check("widget", {"source": "resources", "metrics": metrics}, valid)
        self.check("widget", {"source": "typo"}, False)
        self.check("fragment", {"widgets": {"audio": {"source": "audio"}}}, False)

    def test_widget_metadata_and_instances(self):
        for metadata, valid in [
            ({"name": "Tally", "version": "1.0"}, True),
            ({"name": " "}, False),
            ({"author": "Alice"}, False),
            ({"name": "Tally", "version": 1}, False),
            ({"name": "Tally", "unexpected": True}, False),
        ]:
            self.check("widget", {"metadata": metadata, "source": "timer"}, valid)
        self.check("widget", {"use": "timer"}, False)
        self.check("fragment", {"widgets": {"study": {"metadata": {"name": "Study"}}}}, False)
        for ref, valid in [("timer", True), ("", False), ("../timer", False), (False, False)]:
            self.check("layout", {"islands": [{"widgets": ["study"]}],
                                  "widgets": {"study": {"use": ref}}}, valid)

    def test_setting_declarations_and_instance_values(self):
        for spec, valid in [
            ({"type": "boolean", "default": True}, True),
            ({"type": "integer", "default": 1, "min": 1, "max": 9, "step": 2}, True),
            ({"type": "integer", "default": 3.0, "min": 1.0, "max": 9.0, "step": 2.0}, True),
            ({"type": "integer", "default": 1.5}, False),
            ({"type": "integer", "default": 1, "min": 0.5}, False),
            ({"type": "integer", "default": 1, "step": 1.5}, False),
            ({"type": "number", "default": 0.5, "min": 0, "max": 1}, True),
            ({"type": "choice", "default": "a", "options": {"a": "One"}}, True),
            ({"type": "string", "default": "", "description": "Search query"}, True),
            ({"type": "string", "default": "ok", "label": " "}, False),
            ({"type": "boolean", "default": "true"}, False),
            ({"type": "integer", "default": 2, "step": 0}, False),
            ({"type": "integer", "default": 2**31}, False),
            ({"type": "number", "default": 2, "step": 0.5}, False),
            ({"type": "choice", "default": "a", "options": {}}, False),
            ({"type": "choice", "default": "a", "options": {"a": ""}}, False),
            ({"type": "choice", "default": "a"}, False),
            ({"type": "string"}, False),
            ({"type": "text", "default": ""}, False),
            (False, False),
        ]:
            self.check("widget", {"source": "timer", "settings": {"option_1": spec}}, valid)
        for settings, valid in [
            ({"unit": "set", "active": False, "amount": 1.5}, True),
            ({"bad-key": 1}, False),
            ({"unit": {"type": "string", "default": ""}}, False),
            ({"unit": ["rep"]}, False),
            ({"unit": None}, False),
        ]:
            # The static layout schema cannot know which settings audio declares.
            self.check("fragment", {"widgets": {"audio": {"settings": settings}}}, valid,
                       runtime=False)
        self.check("layout", {"islands": [], "defaults": {"settings": {}}}, False)

    def test_declarations_can_be_completed_by_later_updates(self):
        for island, patch in [
            ({"id": "extra"}, {"widgets": ["network"]}),
            (
                {"id": "extra", "position": "center", "widgets": ["bar.clock"],
                 "dynamic": {"feedback_ms": 500}},
                {"dynamic": {"activities": ["timer"]}},
            ),
        ]:
            declaration = {"islands": [island]}
            update = {"islands": {"update": {"extra": patch}}}
            self.check("fragment", declaration, True, completion=update)
            self.check("fragment", declaration, True, runtime=False)
            self.check("layout", declaration, False)
            for edit in [{"append": [island]}, {"insert": [{"before": "system", "items": [island]}]}]:
                self.check("fragment", {"islands": edit}, False, completion=update)
                self.check("layout", {"imports": ["base.yaml"], "islands": edit}, False)

        for widgets in [[], ["audio", "audio"], {"append": ["audio"]}]:
            self.check("fragment", {"islands": [{"id": "extra", "widgets": widgets}]}, False)

    def test_widget_replacements_and_edits(self):
        for value, valid in [
            (["network"], True),
            ([], False),
            (["audio", "audio"], False),
            ({"append": ["network"]}, True),
            ({"append": ["network", "network"]}, False),
            ({"insert": [{"after": "audio", "items": [" "]}]}, False),
            ({"insert": [{"before": "audio", "after": "audio", "items": ["timer"]}]}, False),
        ]:
            update = {"islands": {"update": {"system": {"widgets": value}}}}
            self.check("fragment", update, valid)
            self.check("layout", {"imports": ["base.yaml"], **update}, valid)

    def test_complete_rules(self):
        when = {"when": {"active": True}}
        paint = {"set": {"color": "blue"}}
        for rule, valid in [
            (when, False),
            (paint, False),
            ({**when, **paint}, True),
            ({**when, "set": {}}, False),
            ({"when": {"n": {"gt": True}}, **paint}, False),
            ({"when": {"n": {"bad": 1}}, **paint}, False),
            ({"when": {"n": {"gte": 1}}, **paint}, True),
        ]:
            settings = {"defaults": {"rules": [rule]}}
            self.check("fragment", settings, valid)
            self.check("layout", {"islands": [], **settings}, valid)

    def test_dynamic_membership(self):
        for activities, feedback, valid in [
            ([], [], False),
            (["timer", "timer"], [], False),
            (["timer"], ["audio", "audio"], False),
            ({"left": [], "right": []}, [], False),
            ({"right": ["timer", "timer"]}, [], False),
            ({"left": [], "right": ["timer"]}, ["audio"], True),
            (["timer"], [], True),
        ]:
            clock = {
                "position": "center",
                "widgets": ["bar.clock"],
                "dynamic": {"activities": activities, "feedback": feedback},
            }
            for kind in ("layout", "fragment"):
                self.check(kind, {"islands": [clock, SYSTEM]}, valid)

    def test_dynamic_neighbors(self):
        for mode in ("fixed", "push", "slide"):
            clock = {"position": "center", "widgets": ["bar.clock"],
                     "dynamic": {"activities": ["timer"], "neighbors": mode}}
            for kind in ("layout", "fragment"):
                self.check(kind, {"islands": [clock]}, mode != "slide")

    def test_activity_updates(self):
        flat = ["timer"]
        split = {"left": ["timer"], "right": ["stopwatch"]}
        for original, activities, valid in [
            (flat, split, True),
            (split, flat, True),
            (split, {"left": []}, True),
            (flat, {"append": ["stopwatch"]}, True),
            (split, {"right": {"append": ["media"]}}, True),
            (flat, {"remove": False}, False),
            (split, {"left": {"update": {}}}, False),
            (split, {"right": ["timer", "timer"]}, False),
            (flat, {"left": [], "append": ["media"]}, False),
        ]:
            clock = {
                "id": "now",
                "position": "center",
                "widgets": ["bar.clock"],
                "dynamic": {"activities": original},
            }
            patch = {"now": {"dynamic": {"activities": activities}}}
            self.check("fragment", {"islands": {"update": patch}}, valid, base={"islands": [clock]})

    def test_runtime_dependencies(self):
        self.check("fragment", {"islands": {"remove": ["absent"]}}, True, runtime=False)
        self.check("fragment", {"bar": {"background": "missing-ink"}}, True, runtime=False)
        self.check("widget", {"source": "audio", "format": "hh:mm"}, True, runtime=False)


if __name__ == "__main__":
    unittest.main()
