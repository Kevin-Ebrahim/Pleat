"""Exercise the actual Quickshell model without using a desktop session."""

import json
import os
import shutil
import subprocess
import unittest

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


def terminal_status(binary, env):
    reader, writer = os.openpty()
    with os.fdopen(reader, "rb") as terminal:
        with os.fdopen(writer, "wb") as output:
            result = subprocess.run([binary, "status"], env=env, stdout=output,
                                    stderr=subprocess.PIPE, text=True, timeout=6)
        return result, " ".join(terminal.read1(4096).decode().split()) if result.returncode == 0 else ""


class ReloadSession(SwayTest):
    def setUp(self):
        super().setUp()
        self.layout = self.home / "pleat.yaml"
        self.layout.write_text("islands: [{widgets: [audio, network]}]")

    def expect(self, revision, ids, opened, error=None):
        def matches():
            result = self.ipc("status")
            if result.returncode or not result.stdout.lstrip().startswith("{"):
                return False
            state = json.loads(result.stdout)
            config = state["config"]
            if error and error not in config["error"]:
                return False
            if not error and config["error"]:
                return False
            return (config["revision"] == revision and state["audio"] == opened
                    and [w["id"] for w in state["widgets"]] == ids)
        self.wait_for(matches)

    def status(self):
        result = self.ipc("status")
        result.check_returncode()
        return json.loads(result.stdout)


class CustomLaunchTest(ReloadSession):
    def test_validator_start_failure_is_final_even_after_automatic_recovery(self):
        validator = self.home / "validator"
        self.env.update(PLEAT_EXECUTABLE=str(validator), PLEAT_SNAPSHOT=json.dumps(snapshot(self.layout, self.env)))
        self.host = self.start("qs", "-n", "-p", ROOT / "ui")
        self.expect(1, ["audio", "network"], False)

        request = self.ipc("requestReload").stdout.strip()

        def outcome(token=request):
            return json.loads(self.ipc("reloadResult", token).stdout)

        self.wait_for(lambda: outcome()["state"] != "pending")
        failed = outcome()
        self.assertEqual(failed["state"], "failed")
        self.assertIn("validator", failed["error"])
        self.expect(1, ["audio", "network"], False, "validator")

        validator.symlink_to(ROOT / "pleat")
        self.layout.write_text("islands: [{widgets: [stopwatch]}]")
        self.expect(2, ["stopwatch"], False)
        self.assertEqual(outcome(), failed)

        # Hold a completed check open while a save and another manual reload
        # arrive. The older result must not answer the newer request.
        validator.rename(self.home / "real-validator")
        gate = self.home / "release"
        os.mkfifo(gate)
        validator.write_text("""#!/bin/sh
"$HOME/real-validator" "$@" || exit $?
if [ "$1" = check ] && [ ! -e "$HOME/blocked" ]; then
    exec 3<> "$HOME/release"
    touch "$HOME/blocked"
    read -r line <&3
fi
""")
        validator.chmod(0o700)
        held = self.ipc("requestReload").stdout.strip()
        self.wait_for((self.home / "blocked").exists)
        with os.fdopen(os.open(gate, os.O_WRONLY | os.O_NONBLOCK), "wb") as release:
            try:
                self.layout.write_text("islands: [{widgets: [timer]}]")
                newer = self.ipc("requestReload").stdout.strip()
                self.assertEqual(outcome(held)["state"], "superseded")
                self.assertEqual(outcome(newer)["state"], "pending")
            finally:
                release.write(b"go\n")
        self.expect(3, ["timer"], False)
        self.assertEqual(outcome(newer)["state"], "applied")
        self.assertEqual(outcome(held)["state"], "superseded")

    def test_reload_preserves_exact_numbers_and_the_last_accepted_declaration(self):
        widget = self.home / "widgets/demo.yaml"
        widget.parent.mkdir()
        widget.write_text("""icon: D
settings: {n: {type: number, default: 0, max: 9007199254740995}}
action: [echo, '{settings.n}']
""")

        def save(value):
            self.layout.write_text(f"islands: [{{widgets: [demo]}}]\nwidgets: {{demo: {{settings: {{n: {value}}}}}}}")

        def cli(*args):
            return subprocess.run([ROOT / "pleat", *args], env=self.env, text=True,
                                  capture_output=True, timeout=6, check=True)

        save(9007199254740992)
        launch = json.loads(cli("check", "--json", "--runtime-report", "--config", self.layout).stdout)
        launch["watch"] = []
        self.env.update(PLEAT_SNAPSHOT=json.dumps(launch), PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        self.host = self.start("qs", "-n", "-p", ROOT / "ui")
        self.expect(1, ["demo"], False)
        save(9007199254740993)
        output = " ".join(cli("reload").stdout.split())
        self.assertIn("demo.n 9007199254740992 → 9007199254740993", output)
        self.expect(2, ["demo"], False)
        save(9007199254740997)
        rejected = cli("reload").stderr
        self.assertIn("received 9007199254740997", rejected)
        self.assertIn("Declared as number at most 9007199254740995", rejected)
        self.assertIn("revision 2 with demo.n set to 9007199254740993", rejected)

        save("[1, 2]")
        invalid = cli("reload").stderr
        self.assertIn("demo.n received [1,2]", invalid)
        self.assertIn("expected a boolean, number or text", invalid)
        self.assertIn("Last accepted declaration", invalid)
        self.assertIn("number at most 9007199254740995", invalid)
        self.assertIn("revision 2 with demo.n set to 9007199254740993", invalid)

        widget.write_text("icon: D\naction: [echo]")
        save(4)
        removed = cli("reload").stderr
        self.assertIn("demo.n received 4 (unknown widget setting)", removed)
        self.assertIn("Last accepted declaration", removed)
        self.assertIn("number at most 9007199254740995", removed)
        self.assertIn("revision 2 with demo.n set to 9007199254740993", removed)

    def test_reload_remembers_rejection_after_profile_recovery(self):
        examples = ROOT / "config/examples"
        shutil.copytree(examples / "widgets/tally", self.home / "widgets/tally")
        self.layout.write_text("profiles: {desk: desk.yaml}\n" + (examples / "instances.yaml").read_text())
        desk = self.home / "desk.yaml"

        def save(value):
            desk.write_text("widgets: {reps: {settings: {increment: %d}}}" % value)

        def cli(*args):
            return subprocess.run([ROOT / "pleat", *args], env=self.env, text=True,
                                  capture_output=True, timeout=6, check=True)

        save(2)
        # Let the first manual reload own the edit. Its accepted snapshot restores
        # the regular file watches for rejection and automatic recovery below.
        launch = json.loads(cli("check", "--json", "--runtime-report", "--config", self.layout,
                                "--profile", "desk").stdout)
        launch["watch"] = []
        self.env.update(PLEAT_SNAPSHOT=json.dumps(launch), PLEAT_PROFILE="desk",
                        PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        self.host = self.start("qs", "-n", "-p", ROOT / "ui")
        self.expect(1, [], False)
        desk.write_text("""islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: {right: [reps]}}
  - widgets: [timer]
widgets: {reps: {settings: {increment: 4}}}
""")
        output = cli("reload").stdout
        self.assertCountEqual([" ".join(line.split()) for line in output.splitlines()],
                              ["Reloaded revision 2", "Updated reps", "reps.increment 2 → 4",
                               "Removed sets", "Added timer"])
        self.expect(2, ["timer"], False)
        save(11)
        failed = cli("reload")
        self.assertEqual(failed.stdout, "")
        for text in ("~/desk.yaml:1", "reps.increment received 11", "must be at most 10",
                     "integer from 1 to 10", "revision 2", "set to 4"):
            self.assertIn(text, failed.stderr)
        self.expect(2, ["timer"], False, "must be at most 10")

        result, status = terminal_status(ROOT / "pleat", self.env)
        result.check_returncode()
        for text in ("Config ~/pleat.yaml", "Profile desk", "Display HEADLESS-1", "Revision 2",
                     "Widgets 3 (active providers)", "Last error", "~/desk.yaml", "must be at most 10"):
            self.assertIn(text, status)
        raw = json.loads(cli("status", "--json").stdout)["config"]
        self.assertIn(str(desk), raw["error"])
        self.assertEqual(raw["revision"], 2)

        request = self.ipc("requestReload").stdout.strip()
        self.wait_for(lambda: json.loads(self.ipc("reloadResult", request).stdout)["state"] == "rejected")
        desk.write_text("reset: [widgets.reps.settings.increment]")
        self.expect(3, [], False)
        earlier = json.loads(self.ipc("reloadResult", request).stdout)
        self.assertEqual(earlier["details"]["reason"], "must be at most 10")
        self.assertEqual(earlier["details"]["receivedJson"], "11")
        self.assertEqual(earlier["details"]["acceptedJson"], "4")
        self.assertEqual(earlier["revision"], 2)
        desk.write_text("widgets: {reps: {settings: {increment: [1, 2]}}}")
        early = cli("reload").stderr
        self.assertIn("~/desk.yaml:1", early)
        self.assertIn("reps.increment received [1,2]", early)
        self.assertIn("integer from 1 to 10", early)
        self.assertIn("set to 1", early)
        save(9007199254740993)
        rejection = cli("reload").stderr
        self.assertIn("received 9007199254740993", rejection)
        self.assertIn("set to 1", rejection)
        save(3)
        self.expect(4, [], False)
        self.assertIn("Already up to date", cli("reload").stdout)
        self.assertEqual(json.loads(cli("status").stdout)["config"], json.loads(cli("status", "--json").stdout)["config"])
        self.assertEqual(json.loads(self.ipc("summary").stdout)["profile"], "desk")


    def test_editing_widget_and_shared_scroll_behavior_reloads_the_shell(self):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        self.env["PLEAT_EXECUTABLE"] = str(ROOT / "pleat")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(self.layout, self.env))
        self.host = self.start("qs", "-n", "-p", shell)
        self.expect(1, ["audio", "network"], False)
        self.ipc("toggleAudio").check_returncode()
        self.expect(1, ["audio", "network"], True)

        channel = shell / "widgets/audio/AudioChannel.qml"
        channel.write_text(channel.read_text().replace(
            "id: root", 'id: root\n    Component.onCompleted: console.log("EDIT_SEEN")', 1))
        self.expect(1, ["audio", "network"], False)
        self.ipc("toggleAudio").check_returncode()
        self.wait_for(lambda: (self.home / "test.log").read_text().count("EDIT_SEEN") == 2)

        # The popup owns a scroll behavior even before a widget is opened.
        scroll = shell / "components/PanelScroll.qml"
        scroll.write_text(scroll.read_text().replace(
            "id: root", 'id: root\n    Component.onCompleted: console.log("SCROLL_RELOADED")', 1))
        self.wait_for(lambda: "SCROLL_RELOADED" in (self.home / "test.log").read_text())
        self.expect(1, ["audio", "network"], False)
        self.ipc("toggleAudio").check_returncode()
        self.expect(1, ["audio", "network"], True)

    def test_upgrade_preserves_previous_layout_while_yaml_is_invalid(self):
        self.layout.write_text("islands: [{widgets: [audio, network], gap: 12, padding: 4}]")
        saved = snapshot(self.layout, self.env)
        config = saved["config"]
        config["island"] = config.pop("islands")[-1]["style"]
        self.env["PLEAT_SNAPSHOT"] = json.dumps(saved)
        self.layout.write_text("islands: [")
        self.host = self.start("qs", "-n", "-p", ROOT / "ui")
        self.wait_for(lambda: self.ipc("status").stdout.lstrip().startswith("{"))
        self.ipc("reload").check_returncode()
        self.expect(1, ["audio", "network"], False, "pleat.yaml")
        groups = self.status()["layout"]["islands"]
        self.assertEqual([g["widgets"] for g in groups], [["bar.workspaces"], ["bar.clock"], ["audio", "network"]])
        self.assertEqual(groups[-1]["width"], 2 * 36 + 12 + 2 * 4)
        self.ipc("toggleAudio").check_returncode()
        self.expect(1, ["audio", "network"], True, "pleat.yaml")
        self.layout.write_text("islands: [{widgets: [audio]}, {widgets: [network]}]")
        self.expect(2, ["audio", "network"], True)
        groups = self.status()["layout"]["islands"]
        self.assertEqual(len(groups), 4)
        self.assertEqual([group["width"] for group in groups[-2:]], [36, 36])

    def test_profile_override_survives_reload_and_missing_file(self):
        self.layout.write_text("islands: [{widgets: [network]}]\nprofiles: {desk: desk.yaml}")
        desk = self.home / "desk.yaml"
        desk.write_text("islands: [{widgets: [audio]}]")
        self.host = self.start("./pleat", "--config", self.layout, "--profile", "desk")
        self.expect(1, ["audio"], False)
        self.ipc("toggleAudio").check_returncode()
        desk.unlink()
        self.expect(1, ["audio"], True, "desk.yaml")
        desk.write_text("islands: [{widgets: [network, audio]}]")
        self.expect(2, ["network", "audio"], True)


class ReloadTest(ReloadSession):
    def setUp(self):
        super().setUp()
        self.host = self.start("./pleat", "--config", self.layout)
        self.expect(1, ["audio", "network"], False)

    def test_invalid_edit_recovers_without_losing_open_panel(self):
        self.ipc("toggleAudio").check_returncode()
        replacement = self.home / "replacement"
        replacement.write_text("islands: [{widgets: [network, audio]}]")
        replacement.replace(self.layout)
        self.expect(2, ["network", "audio"], True)

        self.layout.write_text("islands: [")
        self.expect(2, ["network", "audio"], True, "pleat.yaml")
        self.layout.write_text("islands: [{widgets: [reading, audio]}]")
        self.expect(2, ["network", "audio"], True, "no definition")
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text('icon: R\naction: ["true"]')
        self.expect(3, ["reading", "audio"], True)
        widget.write_text('icon: R\nsize: 70\naction: ["true"]')
        self.expect(3, ["reading", "audio"], True, "reading.size")
        widget.write_text('icon: R\nsize: 20\naction: ["true"]')
        self.expect(4, ["reading", "audio"], True)

        self.layout.write_text("islands: [{widgets: [reading]}]")
        self.expect(5, ["reading"], False)

    def test_package_setting_restarts_probe_with_one_literal_argument(self):
        package = self.home / "widgets/search"
        package.mkdir(parents=True)
        (package / "widget.yaml").write_text("""
icon: X
action: ["true"]
status: [./read, "{settings.query}"]
settings:
  query: {type: string, default: all}
""")
        script = package / "read"
        script.write_text("""#!/bin/sh
printf '%s\\n' "$#" "$1" > "$HOME/args"
echo '{"enabled":true}'
""")
        script.chmod(0o755)
        args = self.home / "args"
        layout = "islands: [{widgets: [search]}]"
        self.layout.write_text(layout)
        self.expect(2, ["search"], False)
        self.wait_for(lambda: args.exists() and args.read_text() == "1\nall\n")
        query = """a "literal" $HOME * 'quoted'"""
        self.layout.write_text(layout + "\nwidgets: {search: {settings: {query: "
                               + json.dumps(query) + "}}}")
        self.expect(3, ["search"], False)
        self.wait_for(lambda: args.read_text() == f"1\n{query}\n")

    def test_machine_mapping_changes_reselect_the_profile(self):
        (self.home / "desk.yaml").write_text("islands: [{widgets: [audio]}]")
        layout = "islands: [{widgets: [network]}]\nprofiles: {desk: desk.yaml}\n"
        host = json.dumps(os.uname().nodename)
        self.layout.write_text(layout + f"machines: {{{host}: desk}}")
        self.expect(2, ["audio"], False)
        self.layout.write_text(layout)
        self.expect(3, ["network"], False)

    def test_nested_imports_reload_and_recover_with_audio_open(self):
        self.ipc("toggleAudio").check_returncode()
        self.layout.write_text("imports: [parts/base.yaml]")
        self.expect(1, ["audio", "network"], True, "base.yaml")
        base = self.home / "parts/base.yaml"
        base.parent.mkdir()
        base.write_text("imports: [style.yaml]\nislands: [{widgets: [network, audio]}]")
        self.expect(1, ["audio", "network"], True, "style.yaml")
        style = base.with_name("style.yaml")
        style.write_text("defaults: {padding: 6}")
        self.expect(2, ["network", "audio"], True)
        style.write_text("defaults: {padding: 90}")
        self.expect(2, ["network", "audio"], True, "style.yaml: line 1")
        replacement = base.with_name("new.yaml")
        replacement.write_text("defaults: {padding: 7}")
        replacement.replace(style)
        self.expect(3, ["network", "audio"], True)
        style.write_text("imports: [base.yaml]")
        self.expect(3, ["network", "audio"], True, "import cycle")
        style.write_text("defaults: {padding: 7}")
        self.expect(3, ["network", "audio"], True)

    def test_revision_ignores_setting_order_but_preserves_choices_rules_and_islands(self):
        widget = self.home / "widgets/mode.yaml"
        widget.parent.mkdir()
        widget.write_text("""icon: M
status: [echo, '{"mode":"quiet"}']
selection:
  field: mode
  options: {quiet: Quiet, normal: Normal}
  set: [echo, "{value}"]
""")
        bar = "edge: 12, top: 8"
        islands = ["{id: first, widgets: [mode]}", "{id: second, widgets: [audio]}"]
        rules = ["{when: {mode: quiet}, set: {color: red}}",
                 "{when: {mode: quiet}, set: {color: blue}}"]

        def save():
            self.layout.write_text(
                f"bar: {{{bar}}}\nislands: [{', '.join(islands)}]\n"
                f"widgets:\n  mode:\n    rules: [{', '.join(rules)}]\n"
            )

        save()
        self.expect(2, ["mode", "audio"], False)
        self.ipc("toggleAudio").check_returncode()
        self.expect(2, ["mode", "audio"], True)

        # Clearing an error confirms the next validation actually finished.
        self.layout.write_text("islands: [")
        self.expect(2, ["mode", "audio"], True, "pleat.yaml")
        bar = "top: 8, edge: 12"
        save()
        self.expect(2, ["mode", "audio"], True)

        widget.write_text(widget.read_text().replace("quiet: Quiet, normal: Normal",
                                                     "normal: Normal, quiet: Quiet"))
        self.expect(3, ["mode", "audio"], True)
        rules.reverse()
        save()
        self.expect(4, ["mode", "audio"], True)
        islands.reverse()
        save()
        self.expect(5, ["audio", "mode"], True)

    def test_moving_and_replacing_a_package_reloads_its_manifest(self):
        package = self.home / "widgets/timer"
        package.mkdir(parents=True)
        manifest = package / "widget.yaml"
        manifest.write_text("source: stopwatch\nicon: S")
        self.layout.write_text("islands: [{widgets: [timer]}]")
        self.expect(2, ["timer"], False)
        self.assertEqual(self.status()["widgets"][0]["icon"], "S")

        backup = self.home / "backup"
        package.rename(backup)
        self.expect(3, ["timer"], False)
        self.assertNotEqual(self.status()["widgets"][0]["icon"], "S")
        backup.rename(package)
        self.expect(4, ["timer"], False)

        replacement = self.home / "replacement"
        replacement.mkdir()
        (replacement / "widget.yaml").write_text("source: stopwatch\nicon: B")
        package.rename(backup)
        replacement.rename(package)
        self.expect(5, ["timer"], False)
        self.assertEqual(self.status()["widgets"][0]["icon"], "B")
        manifest.write_text("source: stopwatch\nicon: C")
        self.expect(6, ["timer"], False)
        self.assertEqual(self.status()["widgets"][0]["icon"], "C")

    def test_replacing_a_package_helper_refreshes_the_running_provider(self):
        package = self.home / "widgets/light"
        package.mkdir(parents=True)
        (package / "widget.yaml").write_text('icon: L\naction: ["true"]\nstatus: [./read]\ninterval: 86400')
        helper = package / "read"
        helper.write_text("""#!/bin/sh
echo true >> "$HOME/calls"
echo '{"enabled":true}'
""")
        helper.chmod(0o755)
        self.layout.write_text("islands: [{widgets: [lamp]}]\nwidgets: {lamp: {use: light}}")
        self.expect(2, ["lamp"], False)
        self.wait_for(lambda: self.status()["widgets"][0]["active"])

        replacement = self.home / "replacement"
        replacement.write_text(helper.read_text().replace("true", "false"))
        replacement.chmod(0o755)
        replacement.replace(helper)
        self.expect(3, ["lamp"], False)
        self.wait_for(lambda: (self.home / "calls").read_text().splitlines() == ["true", "false"])
        self.wait_for(lambda: self.status()["widgets"][0]["active"] is False)
        self.assertFalse(self.status()["widgets"][0]["failed"])

        # The watch must follow the replacement and pick up its next in-place edit.
        helper.write_text(helper.read_text().replace("false", "true"))
        self.expect(4, ["lamp"], False)
        self.wait_for(lambda: self.status()["widgets"][0]["active"])
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["true", "false", "true"])

    def test_missing_package_recovers_and_executes_its_own_status_command(self):
        self.layout.write_text("islands: [{widgets: [lamp]}]\nwidgets: {lamp: {use: light}}")
        self.expect(1, ["audio", "network"], False, "no definition")
        package = self.home / "widgets/light"
        package.mkdir(parents=True)
        manifest = package / "widget.yaml"
        manifest.write_text('icon: L\naction: ["true"]\nstatus: [./read]\n')
        self.expect(1, ["audio", "network"], False, "expected an executable")
        helper = package / "read"
        helper.write_text("""#!/bin/sh
echo '{"enabled":true}'
""")
        helper.chmod(0o755)
        self.expect(2, ["lamp"], False)
        self.wait_for(lambda: self.status()["widgets"][0]["active"])
        manifest.write_text("icon: [")
        self.expect(2, ["lamp"], False, "widget.yaml")
        manifest.write_text('icon: B\naction: ["true"]\n')
        self.expect(3, ["lamp"], False)

    def test_reordering_and_styling_do_not_restart_a_provider(self):
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text("""
icon: R
action: ["true"]
status: [sh, -c, 'echo probe >> "$HOME/calls" && echo ''{"enabled":true}''']
""")
        self.layout.write_text("islands: [{widgets: [reading, audio]}]")
        self.expect(2, ["reading", "audio"], False)
        calls = self.home / "calls"
        self.wait_for(calls.is_file)
        self.layout.write_text("islands: [{widgets: [audio, reading]}]\ndefaults: {opacity: 0.6}")
        self.expect(3, ["audio", "reading"], False)
        self.assertEqual(calls.read_text().splitlines(), ["probe"])

        widget.write_text(widget.read_text().replace("echo probe", "echo replacement"))
        self.expect(4, ["audio", "reading"], False)
        self.wait_for(lambda: "replacement" in calls.read_text())
        self.assertEqual(calls.read_text().splitlines(), ["probe", "replacement"])

    def test_night_light_status_without_temperature(self):
        self.layout.write_text("""
islands: [{widgets: [night-light]}]
widgets:
  night-light:
    status: [echo, '{"enabled":true}']
""")
        self.expect(2, ["night-light"], False)
        self.wait_for(lambda: self.status()["widgets"][0]["active"])
        widget = self.status()["widgets"][0]
        self.assertFalse(widget["failed"])
        self.assertNotIn("value", widget)

    def test_empty_definition_keeps_open_panel_and_reading(self):
        widget = self.home / "widgets/reader.yaml"
        widget.parent.mkdir()
        definition = """status: [echo, '{"enabled":true,"level":40}']
popup: {}
slider: {field: level, min: 0, max: 100, set: [echo, "{value}"]}
"""
        widget.write_text(definition)
        self.layout.write_text("""islands: [{widgets: [reader]}]
widgets: {reader: {icon: R, action: [echo]}}
""")
        self.expect(2, ["reader"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 40)
        self.ipc("togglePopup", "reader").check_returncode()
        self.wait_for(lambda: self.status()["popup"] == "reader")
        widget.write_text("")
        self.expect(2, ["reader"], False, "reader.yaml")
        state = self.status()
        self.assertEqual(state["popup"], "reader")
        self.assertEqual(state["widgets"][0]["value"], 40)
        widget.write_text(definition)
        self.expect(2, ["reader"], False)
        self.assertEqual(self.status()["popup"], "reader")

    def test_invalid_slider_edit_preserves_the_last_reading(self):
        original = """islands: [{widgets: [night-light]}]
widgets:
  night-light:
    status: [echo, '{"enabled":true,"temperature":4000}']
"""
        self.layout.write_text(original)
        self.expect(2, ["night-light"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 4000)
        self.layout.write_text(original + "    slider: {field: enabled}\n")
        self.expect(2, ["night-light"], False, "night-light.slider.field")
        self.assertEqual(self.status()["widgets"][0]["value"], 4000)
        self.layout.write_text(original)
        self.expect(2, ["night-light"], False)

    def test_failed_slider_write_preserves_the_newest_preview(self):
        self.check_slider_write()

    def test_slider_retries_failed_target_after_reversal(self):
        self.check_slider_write(reverse="after")

    def test_slider_reversal_during_successful_write_only_writes_once(self):
        self.check_slider_write(reverse="during", succeed=True)

    def test_slider_reversal_during_failed_write_retries(self):
        self.check_slider_write(reverse="during")

    def check_slider_write(self, reverse=None, succeed=False):
        directory = self.home / "widgets"
        directory.mkdir()
        (directory / "reading.yaml").write_text("""
icon: R
status: [sh, -c, 'sh "$HOME/read"']
popup: {qml: Reading.qml}
slider:
  field: level
  min: 0
  max: 100
  set: [sh, -c, 'sh "$HOME/set" "$1"', reading, "{value}"]
""")
        (self.home / "read").write_text("""
level=$(cat "$HOME/level")
if [ "$level" = 10 ]; then touch "$HOME/confirmed"; fi
printf '{"enabled":true,"level":%d}' "$level"
""")
        (directory / "Reading.qml").write_text("""
import QtQuick
Item {
    required property var widget
    implicitHeight: 50
    property bool first: true
    Component.onCompleted: widget.setValue(10)
    Connections {
        target: widget
        function onWritingChanged() {
            if (!first) return
            if (widget.writing) {
                widget.setValue(50)
                widget.setValue(70)
                if (REVERSE === "during") widget.setValue(10)
            } else {
                first = false
                if (REVERSE === "after") Qt.callLater(() => widget.setValue(10))
            }
        }
    }
}
""".replace("REVERSE", json.dumps(reverse)))
        (self.home / "set").write_text("""
echo "$1" >> "$HOME/writes"
if [ "$(wc -l < "$HOME/writes")" = 1 ]; then
    sleep 0.2
    [ -f "$HOME/succeed" ] || exit 1
else
    [ ! -f "$HOME/succeed" ] || exit 1
    while [ -f "$HOME/hold" ]; do sleep 0.02; done
fi
echo "$1" > "$HOME/level"
""")
        level = self.home / "level"
        level.write_text("40")
        hold = self.home / "hold"
        if succeed:
            (self.home / "succeed").touch()
        else:
            hold.touch()
        writes = self.home / "writes"
        self.layout.write_text("islands: [{widgets: [reading]}]")
        self.expect(2, ["reading"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 40)
        self.ipc("togglePopup", "reading").check_returncode()
        if succeed:
            self.wait_for(lambda: level.read_text().strip() == "10")
            self.wait_for(lambda: (self.home / "confirmed").exists() or len(writes.read_text().splitlines()) > 1)
            self.assertEqual(writes.read_text().splitlines(), ["10"])
            widget = self.status()["widgets"][0]
            self.assertEqual(widget["value"], 10)
            self.assertFalse(widget["failed"])
            return
        expected = 10 if reverse else 70
        try:
            self.wait_for(lambda: writes.exists() and len(writes.read_text().splitlines()) >= 2)
            self.assertEqual(writes.read_text().splitlines(), ["10", str(expected)])
            widget = self.status()["widgets"][0]
            self.assertEqual(widget["value"], expected)
            self.assertFalse(widget["failed"])
        finally:
            hold.unlink()
        self.wait_for(lambda: level.read_text().strip() == str(expected))

    def test_failed_probe_invalidates_slider_until_recovery(self):
        probe = self.home / "probe"
        probe.write_text("""echo '{"enabled":true,"level":40}'""")
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text("""
icon: R
status: [sh, -c, 'sh "$HOME/probe"']
popup: {duration: 0}
slider: {field: level, min: 0, max: 100, set: [echo, "{value}"]}
""")
        self.layout.write_text("islands: [{widgets: [reading]}]")
        self.expect(2, ["reading"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 40)
        for failure in ("echo invalid", probe.read_text() + "; exit 1"):
            probe.write_text(failure)
            self.ipc("togglePopup", "reading").check_returncode()
            self.wait_for(lambda: self.status()["widgets"][0]["failed"])
            self.assertNotIn("value", self.status()["widgets"][0])
            self.ipc("togglePopup", "reading").check_returncode()
            probe.write_text("""echo '{"enabled":true,"level":60}'""")
            self.ipc("togglePopup", "reading").check_returncode()
            self.wait_for(lambda: self.status()["widgets"][0].get("value") == 60)
            self.ipc("togglePopup", "reading").check_returncode()

    def test_single_widget_popup_survives_edits_and_switches_to_audio(self):
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text("""
icon: R
action: ["true"]
status: [echo, '{"enabled":true,"level":40}']
popup: {duration: 0}
slider: {field: level, min: 0, max: 100, set: [echo, "{value}"]}
""")
        self.layout.write_text("islands: [{widgets: [reading]}]")
        self.expect(2, ["reading"], False)
        self.ipc("togglePopup", "reading").check_returncode()
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 40)
        self.layout.write_text("islands: [{widgets: [audio, reading]}]\nwidgets:\n  reading: {popup: {width: 360}}")
        self.expect(3, ["audio", "reading"], False)
        self.assertEqual(self.status()["popup"], "reading")
        self.layout.write_text(self.layout.read_text().replace("360", "10"))
        self.expect(3, ["audio", "reading"], False, "popup.width")
        self.assertEqual(self.status()["popup"], "reading")
        self.ipc("toggleAudio").check_returncode()
        self.wait_for(lambda: self.status()["popup"] == "audio")
        self.ipc("togglePopup", "reading").check_returncode()
        self.wait_for(lambda: self.status()["popup"] == "reading")
        self.layout.write_text("islands: [{widgets: [audio]}]")
        self.expect(4, ["audio"], False)
        self.assertIsNone(self.status()["popup"])

    def test_custom_panel_uses_same_provider_and_reloads_in_place(self):
        directory = self.home / "widgets"
        directory.mkdir()
        level = self.home / "level"
        level.write_text("40")
        (directory / "reading.yaml").write_text("""
icon: R
status: [sh, -c, 'printf ''{"enabled":true,"level":%d}'' "$(cat "$HOME/level")"']
popup: {qml: Reading.qml}
slider:
  field: level
  min: 0
  max: 100
  step: 5
  set: [sh, -c, 'echo "$1" > "$HOME/level"', reading, "{value}"]
""")
        qml = directory / "Reading.qml"
        qml.write_text("""
import QtQuick
Item {
    required property var widget
    implicitHeight: 50
    Component.onCompleted: {
        widget.setValue(10)
        widget.setValue(68)
    }
}
""")
        self.layout.write_text("islands: [{widgets: [reading]}]\nreduced_motion: true")
        self.expect(2, ["reading"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("value") == 40)
        self.ipc("togglePopup", "reading").check_returncode()
        self.wait_for(lambda: level.read_text().strip() == "70")
        original = qml.stat()
        updated = directory / "updated.qml"
        updated.write_text(qml.read_text().replace("68", "120"))
        os.utime(updated, ns=(original.st_atime_ns, original.st_mtime_ns))
        updated.replace(qml)
        self.expect(3, ["reading"], False)
        self.wait_for(lambda: level.read_text().strip() == "100")

        # Changing an intermediate link should refresh the open panel too.
        template = qml.read_text()
        for revision, target in [(4, 25), (5, 55)]:
            version = directory / f"panel-{revision}.qml"
            version.write_text(template.replace("120", str(target)))
            link = directory / "next"
            link.symlink_to(version.name)
            link.replace(directory / "current")
            if revision == 4:
                link.symlink_to("current")
                link.replace(qml)
            self.expect(revision, ["reading"], False)
            self.wait_for(lambda: level.read_text().strip() == str(target))
        self.assertEqual(self.status()["popup"], "reading")
        self.ipc("togglePopup", "reading").check_returncode()
        self.wait_for(lambda: self.status()["popup"] is None)

    def test_switch_keeps_both_pages_for_the_fade_and_dismisses_the_new_one(self):
        directory = self.home / "widgets"
        directory.mkdir()
        for name in ("reading", "writing"):
            (directory / f"{name}.yaml").write_text("icon: R\npopup: {qml: Probe.qml}")
        (directory / "Probe.qml").write_text("""
import QtQuick
Item {
    required property var widget
    property string name
    implicitHeight: widget.spec.id === "reading" ? 100 : 160
    Component.onCompleted: {
        name = widget.spec.id
        console.log("opened-" + name)
    }
    Component.onDestruction: console.log("released-" + name)
}
""")
        log = self.home / "test.log"
        for revision, reduced in enumerate(("false", "true"), 2):
            with self.subTest(reduced=reduced):
                self.layout.write_text(f"islands: [{{widgets: [reading, writing]}}]\nreduced_motion: {reduced}")
                self.expect(revision, ["reading", "writing"], False)
                offset = len(log.read_text())
                self.ipc("togglePopup", "reading").check_returncode()
                self.wait_for(lambda: "opened-reading" in log.read_text()[offset:])
                self.ipc("togglePopup", "writing").check_returncode()
                self.assertEqual(self.status()["popup"], "writing")
                self.ipc("togglePopup", "writing").check_returncode()
                self.assertIsNone(self.status()["popup"])
                for name in ("reading", "writing"):
                    self.wait_for(lambda: f"released-{name}" in log.read_text()[offset:])
                events = log.read_text()[offset:]
                self.assertLess(events.index("opened-writing"), events.index("released-reading"))
                self.assertIsNone(self.status()["popup"])

    def test_growing_popup_keeps_the_layer_size_fixed(self):
        directory = self.home / "widgets"
        directory.mkdir()
        (directory / "reading.yaml").write_text("icon: R\npopup: {qml: Probe.qml}")
        (directory / "Probe.qml").write_text("""
import QtQuick
Item {
    id: probe
    required property var widget
    implicitHeight: 100
    Timer {
        interval: 150; running: true; repeat: true
        onTriggered: {
            console.log("layer-height", probe.Window.window.height)
            if (probe.implicitHeight === 100) probe.implicitHeight = 480
            else stop()
        }
    }
}
""")
        self.layout.write_text("islands: [{widgets: [reading]}]")
        self.expect(2, ["reading"], False)
        self.ipc("togglePopup", "reading").check_returncode()
        log = self.home / "test.log"
        self.wait_for(lambda: log.read_text().count("layer-height ") == 2)
        heights = [line.split("layer-height ")[1] for line in log.read_text().splitlines()
                   if "layer-height " in line]
        self.assertEqual(heights[0], heights[1])

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the headless bar")
    def test_opening_audio_keeps_its_neighbour_in_place(self):
        directory = self.home / "widgets"
        directory.mkdir()
        (directory / "reading.yaml").write_text('icon: R\naction: ["true"]')
        self.layout.write_text("""
islands: [{widgets: [reading, audio]}]
widgets: {audio: {popup: {duration: 0}}}
""")
        self.expect(2, ["reading", "audio"], False)

        def neighbour():
            # Capture the left button on the 1280 px test output. Ignore the
            # speaker itself because it highlights while its popup is open.
            left = 1280 - 14 - 2 * 36
            return subprocess.check_output(
                ["grim", "-t", "ppm", "-g", f"{left},10 36x36", "-"], env=self.env, timeout=3
            )

        resting = neighbour()
        self.ipc("toggleAudio").check_returncode()
        self.expect(2, ["reading", "audio"], True)
        self.assertTrue(neighbour() == resting, "Opening Audio moved or obscured the neighbouring button")

    def test_unknown_app_falls_back_to_definition_and_live_symbol(self):
        audio = self.status()["widgets"][0]["icon"]
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text('icon: R\nfallback: "?"\naction: ["true"]')
        self.layout.write_text("""
islands: [{widgets: [reading, audio]}]
widgets:
  reading: {icon: "app:pleat-nonexistent-app"}
  audio: {icon: "app:pleat-nonexistent-app"}
""")
        self.expect(2, ["reading", "audio"], False)
        self.assertEqual([w["icon"] for w in self.status()["widgets"]], ["R", audio])

    def test_icon_override_recovers_from_missing_and_broken_files(self):
        directory = self.home / "widgets"
        directory.mkdir()
        (directory / "reading.yaml").write_text("""
icon: R
active_icon: A
status: [echo, '{"enabled":true}']
popup: {duration: 0}
""")
        self.layout.write_text("""
islands: [{widgets: [reading]}]
widgets: {reading: {active_icon: "./reading.svg"}}
""")
        self.expect(2, ["reading"], False)
        self.ipc("togglePopup", "reading").check_returncode()

        def icon():
            return self.status()["widgets"][0]["icon"]

        self.wait_for(lambda: icon() == "A")
        asset = self.home / "reading.svg"
        asset.write_text("broken")
        self.expect(3, ["reading"], False)
        self.wait_for(lambda: icon() == "A")
        asset.write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8">'
                         '<circle cx="4" cy="4" r="4" fill="blue"/></svg>')
        self.wait_for(lambda: icon().startswith(asset.as_uri()))
        asset.unlink()
        self.wait_for(lambda: icon() == "A")
        self.assertEqual(self.status()["popup"], "reading")

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the headless bar")
    def test_live_font_change_matches_a_new_glyph(self):
        directory = self.home / "widgets"
        directory.mkdir()
        for name in ("reading", "writing"):
            (directory / f"{name}.yaml").write_text('icon: WW\ncolor: "#ff0000"\naction: ["true"]')
        self.layout.write_text("islands: [{widgets: [reading]}]\ntheme: {font: sans-serif}")
        self.expect(2, ["reading"], False)
        self.layout.write_text("islands: [{widgets: [reading, writing]}]\ntheme: {font: monospace}")
        self.expect(3, ["reading", "writing"], False)

        # Compare the existing glyph with one first loaded in the new font.
        def glyph(index):
            left = 1280 - 14 - (index + 1) * 36 + 6
            return subprocess.check_output(
                ["grim", "-t", "ppm", "-g", f"{left},16 24x24", "-"], env=self.env, timeout=3
            ).split(b"\n", 3)[3]

        def matches():
            live = glyph(1)
            return max(live[::3]) > 140 and live == glyph(0)

        self.wait_for(matches)

    def open_icon(self, icon):
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text(f'icon: "{icon}"\nfallback: R\npopup: {{duration: 0}}')
        self.layout.write_text("islands: [{widgets: [reading]}]\ntheme: {source: custom}")
        self.expect(2, ["reading"], False)
        self.ipc("togglePopup", "reading").check_returncode()

    def write_svg(self, path, color):
        path.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8">'
                        f'<rect width="8" height="8" fill="#{color}"/></svg>')

    def expect_icon_color(self, color):
        def painted():
            capture = subprocess.check_output(
                ["grim", "-t", "ppm", "-g", "920,0 360x240", "-"], env=self.env, timeout=3
            )
            pixels = capture.split(b"\n", 3)[3]
            split = 360 * 54 * 3
            rgb = bytes.fromhex(color)
            return rgb in pixels[:split] and rgb in pixels[split:]

        self.wait_for(painted)
        self.assertEqual(self.status()["popup"], "reading")

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the headless bar")
    def test_retarget_icon_link_and_replace_target_preserving_mtime(self):
        assets = self.home / "assets"
        assets.mkdir()
        first = assets / "first.svg"
        second = assets / "second.svg"
        self.write_svg(first, "e91155")
        self.write_svg(second, "22ff44")
        link = self.home / "reading.svg"
        link.symlink_to(first)
        self.open_icon("../reading.svg")
        self.expect_icon_color("e91155")

        pending = self.home / "pending.svg"
        pending.symlink_to(second)
        pending.replace(link)
        self.expect_icon_color("22ff44")

        pending = assets / "pending.svg"
        original = second.stat()
        self.write_svg(pending, "4466ff")
        os.utime(pending, ns=(original.st_atime_ns, original.st_mtime_ns))
        pending.replace(second)
        self.expect_icon_color("4466ff")
        self.write_svg(second, "ddee11")
        self.expect_icon_color("ddee11")

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the headless bar")
    def test_retarget_directory_and_intermediate_icon_links(self):
        themes = self.home / "themes"
        links = self.home / "links"
        for directory in (themes / "first", themes / "second", links):
            directory.mkdir(parents=True)
        self.write_svg(themes / "first/reading.svg", "e91155")
        self.write_svg(links / "green.svg", "22ff44")
        self.write_svg(links / "blue.svg", "4466ff")
        (links / "active.svg").symlink_to("green.svg")
        (themes / "second/reading.svg").symlink_to("../../links/active.svg")
        (themes / "current").symlink_to("first")
        self.open_icon("../themes/current/reading.svg")
        self.expect_icon_color("e91155")

        (themes / "pending").symlink_to("second")
        (themes / "pending").replace(themes / "current")
        self.expect_icon_color("22ff44")

        (links / "pending").symlink_to("blue.svg")
        (links / "pending").replace(links / "active.svg")
        self.expect_icon_color("4466ff")

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the headless bar")
    def test_omarchy_icon_redraw_updates_bar_and_open_panel(self):
        data = self.home / ".local/share"
        entry = data / "applications/pleat-reader.desktop"
        entry.parent.mkdir(parents=True)
        entry.write_text("[Desktop Entry]\nIcon=pleat-book")
        self.open_icon("app:pleat-reader")
        self.assertEqual(self.status()["widgets"][0]["icon"], "R")

        current = self.home / ".local/state/omarchy/current"
        asset = current / "icons/pleat-book.svg"
        asset.parent.mkdir(parents=True)
        link = data / "icons/hicolor/scalable/apps/pleat-book.svg"
        link.parent.mkdir(parents=True)
        link.symlink_to(asset)
        for color in ("e91155", "22ff44"):
            pending = asset.with_suffix(".new")
            self.write_svg(pending, color)
            pending.replace(asset)
            (current / "icons.revision").write_text(color)
            self.expect_icon_color(color)

    def test_integer_like_choices_keep_yaml_order_and_string_identity_on_reload(self):
        directory = self.home / "widgets"
        directory.mkdir()
        mode = directory / "mode.yaml"
        mode.write_text("""
icon: M
status: [echo, '{"mode":"2"}']
popup: {qml: Mode.qml}
selection:
  field: mode
  options: {"10": Ten, auto: Auto, "2": Two, "1": One}
  set: [echo, "{value}"]
""")
        (directory / "Mode.qml").write_text("""
import QtQuick
Item {
    required property var widget
    implicitHeight: 50
    readonly property string order: widget.options.map(o => o.value + "=" + o.label).join(",")
    onOrderChanged: console.log("ORDER", order)
}
""")
        self.layout.write_text("islands: [{widgets: [mode]}]")
        self.expect(2, ["mode"], False)
        self.wait_for(lambda: self.status()["widgets"][0].get("selection") == "2")
        self.ipc("togglePopup", "mode").check_returncode()
        log = self.home / "test.log"
        self.wait_for(lambda: "ORDER 10=Ten,auto=Auto,2=Two,1=One" in log.read_text())
        mode.write_text(mode.read_text().replace('"10": Ten, auto: Auto, "2": Two, "1": One',
                                                 '"1": One, "2": Two, "10": Ten, auto: Auto'))
        self.expect(3, ["mode"], False)
        self.wait_for(lambda: "ORDER 1=One,2=Two,10=Ten,auto=Auto" in log.read_text())
        mode.write_text(mode.read_text().replace('{"mode":"2"}', '{"mode":2}'))
        self.expect(4, ["mode"], False)
        self.wait_for(lambda: self.status()["widgets"][0]["failed"])
        self.assertIsNone(self.status()["widgets"][0]["selection"])

    def test_custom_selection_only_writes_a_valid_change_and_confirms_it(self):
        directory = self.home / "widgets"
        directory.mkdir()
        (self.home / "mode").write_text("quiet")
        (directory / "mode.yaml").write_text("""
icon: M
status: [sh, -c, 'printf ''{"mode":"%s"}'' "$(cat "$HOME/mode")"']
popup: {qml: Mode.qml}
selection:
  field: mode
  options: {quiet: Quiet, normal: Normal}
  set: [sh, -c, 'echo "$1" >> "$HOME/calls" && echo "$1" > "$HOME/mode"', mode, "{value}"]
""")
        (directory / "Mode.qml").write_text("""
import QtQuick
Item {
    required property var widget
    implicitHeight: 50
    Component.onCompleted: {
        widget.choose("unknown")
        widget.choose("quiet")
        widget.choose("normal")
        widget.choose("normal")
    }
}
""")
        self.layout.write_text("islands: [{widgets: [mode]}]")
        self.wait_for(lambda: self.status()["widgets"][0].get("selection") == "quiet")
        self.ipc("togglePopup", "mode").check_returncode()
        self.wait_for(lambda: self.status()["widgets"][0].get("selection") == "normal")
        self.assertEqual((self.home / "calls").read_text().splitlines(), ["normal"])

    @unittest.skipUnless(shutil.which("grim"), "requires grim to inspect the rendered styles")
    def test_live_styles_react_to_data_and_theme_without_restarting_the_provider(self):
        directory = self.home / "widgets"
        directory.mkdir()
        (directory / "meter.yaml").write_text("""
icon: M
popup: {duration: 0}
status: [sh, -c, 'echo probe >> "$HOME/calls" && cat "$HOME/reading"']
""")
        reading = self.home / "reading"
        reading.write_text('{"enabled":true,"level":20,"ratio":1.01,"time":"12:30.5","mode":"off"}')
        palette = self.home / ".local/state/omarchy/current/theme/colors.toml"
        palette.parent.mkdir(parents=True)
        palette.write_text('accent = "#28bda5"')
        layout = """
islands: [{widgets: [meter]}]
defaults:
  background: "#2056cc"
  states:
    open: {background: "#dd33ff"}
  rules:
    - when: {enabled: true, level: {gte: 0, lte: 20}, ratio: 1.01, time: 12:30.5, mode: off}
      set: {background: "#be3301"}
  popup: {background: accent, radius: 10}
"""
        self.layout.write_text(layout)
        self.expect(2, ["meter"], False)

        def painted(bar, panel=None):
            frame = subprocess.check_output(
                ["grim", "-t", "ppm", "-g", "920,0 360x240", "-"], env=self.env, timeout=3
            ).split(b"\n", 3)[3]
            split = 360 * 54 * 3
            return (frame[:split].count(bytes.fromhex(bar)) > 200
                    and (not panel or frame[split:].count(bytes.fromhex(panel)) > 2000))

        self.wait_for(lambda: painted("be3301"))
        reading.write_text('{"enabled":true,"level":null}')
        self.ipc("togglePopup", "meter").check_returncode()
        self.wait_for(lambda: painted("dd33ff", "28bda5"))
        calls = self.home / "calls"
        self.wait_for(lambda: len(calls.read_text().splitlines()) == 2)
        self.layout.write_text(layout.replace("radius: 10", "radius: -1"))
        self.expect(2, ["meter"], False, "radius")
        self.assertTrue(painted("dd33ff", "28bda5"))
        self.layout.write_text(layout.replace("dd33ff", "72dd00"))
        self.expect(3, ["meter"], False)
        palette.write_text('accent = "#ad2482"')
        self.expect(4, ["meter"], False)
        self.wait_for(lambda: painted("72dd00", "ad2482"))
        self.assertEqual(self.status()["popup"], "meter")
        self.assertEqual(len(calls.read_text().splitlines()), 2)
        self.ipc("togglePopup", "meter").check_returncode()
        self.wait_for(lambda: painted("2056cc"))

    @unittest.skipUnless(shutil.which("grim"), "requires grim to capture the popup")
    def test_moving_an_open_widget_reanchors_its_popup_without_restarting_it(self):
        widget = self.home / "widgets/reading.yaml"
        widget.parent.mkdir()
        widget.write_text("""
icon: R
status: [sh, -c, 'echo probe >> "$HOME/calls" && echo ''{"enabled":true}''']
popup: {duration: 0, background: "#7944aa"}
""")
        self.layout.write_text("""
bar: {top: 0}
islands:
  - {position: left, widgets: [bar.workspaces, reading]}
  - {position: right, widgets: [audio]}
""")
        self.expect(2, ["reading", "audio"], False)
        calls = self.home / "calls"
        self.wait_for(lambda: calls.exists() and self.status()["widgets"][0]["active"])
        self.ipc("togglePopup", "reading").check_returncode()
        self.wait_for(lambda: len(calls.read_text().splitlines()) == 2)

        def panel_at(x):
            frame = subprocess.check_output(
                ["grim", "-t", "ppm", "-g", f"{x},60 100x80", "-"], env=self.env, timeout=3)
            return frame.count(bytes.fromhex("7944aa")) > 3000

        self.wait_for(lambda: panel_at(60))
        self.layout.write_text("islands: [{widgets: [audio, reading]}, {widgets: [reading]}]")
        self.expect(2, ["reading", "audio"], False, "duplicate widget")
        self.assertTrue(panel_at(60))
        self.layout.write_text("islands: [{widgets: [audio, reading]}]")
        self.expect(3, ["audio", "reading"], False)
        self.wait_for(lambda: panel_at(1100))
        self.assertFalse(panel_at(60))
        self.assertEqual(self.status()["popup"], "reading")
        self.assertEqual(calls.read_text().splitlines(), ["probe", "probe"])

    @unittest.skipUnless(shutil.which("swaymsg"), "requires swaymsg for headless output resizing")
    def test_center_yields_to_neighbours_and_narrow_screens_scale_without_overlap(self):
        self.layout.write_text("""
bar: {gap: 12}
islands:
  - {id: extra, position: left, widgets: [network], padding: 48}
  - {id: controls, position: right, widgets: [audio]}
""")
        self.expect(2, ["network", "audio"], False)
        initial = self.status()["layout"]["islands"]
        clock = next(group for group in initial if group["id"] == "bar.clock")
        self.assertEqual(clock["x"] + clock["width"] / 2, 640)
        self.ipc("toggleAudio").check_returncode()
        self.env["SWAYSOCK"] = str(next(self.home.glob("sway-ipc.*.sock")))

        def resized(width):
            layout = self.status()["layout"]
            right = layout["islands"][-1]
            return layout if abs(right["x"] + right["width"] - (width - 14)) < 0.01 else None

        for width in (540, 360, 1280):
            subprocess.run(["swaymsg", "-q", f"output HEADLESS-1 mode {width}x720"],
                           env=self.env, timeout=3, check=True)
            layout = self.wait_for(lambda: resized(width))
            groups = sorted(layout["islands"], key=lambda group: group["x"])
            self.assertEqual([g["id"] for g in groups], ["bar.workspaces", "extra", "bar.clock", "controls"])
            for a, b in zip(groups, groups[1:]):
                self.assertLess(a["x"] + a["width"], b["x"])
            self.assertEqual(layout["scale"] < 1, width == 360)
            self.assertTrue(self.status()["audio"])
        self.assertEqual(layout["islands"], initial)


class LauncherMigrationTest(SwayTest):
    def test_same_installation_on_two_displays_uses_the_local_bar(self):
        first = self.home / "first.yaml"
        second = self.home / "second.yaml"
        first.write_text("islands: [{widgets: [timer]}]")
        second.write_text("islands: [{widgets: [stopwatch]}]")
        self.host = self.start("./pleat", "--config", first)
        self.wait_for(lambda: self.ipc("status").stdout.startswith("{"))

        # Both compositors use the same runtime directory and installation.
        original = self.env.pop("WAYLAND_DISPLAY")
        self.start("sway", "-c", self.home / "sway.conf")
        display = self.wait_for(lambda: next((p for p in self.home.glob("wayland-*")
                                             if p.is_socket() and p.name != original), None))
        self.env["WAYLAND_DISPLAY"] = display.name

        def run(*args):
            return subprocess.check_output([ROOT / "pleat", *args], env=self.env, text=True, timeout=6)

        self.assertIn("Started Pleat", run("start", "--config", second))
        try:
            self.assertIn("already running", run("start"))
            self.assertEqual(json.loads(run("status"))["config"]["path"], str(second))
            self.assertIn("Already up to date", run("reload"))
        finally:
            self.assertIn("Stopped Pleat", run("stop"))
        self.env["WAYLAND_DISPLAY"] = original
        self.assertEqual(json.loads(run("status"))["config"]["path"], str(first))


    def test_shell_without_confirmation_support_reports_how_to_restart(self):
        binary = self.home / "pleat"
        built = ROOT / "target/release/pleat"
        shutil.copy2(built if built.exists() else ROOT / "pleat", binary)
        ui = self.home / "ui"
        ui.mkdir()
        (ui / "qmldir").touch()
        (ui / "shell.qml").write_text("""import Quickshell
import Quickshell.Io
ShellRoot {
    IpcHandler {
        target: "pleat"
        function status(): string { return '{"legacy":true}' }
        function reload(): void {}
    }
}""")
        self.host = self.start("qs", "-p", ui)
        self.wait_for(lambda: self.ipc("status").stdout.startswith("{"))
        self.assertEqual(json.loads(subprocess.check_output([binary, "status"], env=self.env, timeout=5)),
                         {"legacy": True})
        status, _ = terminal_status(binary, self.env)
        reload = subprocess.run([binary, "reload"], env=self.env, text=True, capture_output=True, timeout=6)
        for command in (status, reload):
            self.assertNotEqual(command.returncode, 0)
            self.assertIn("pleat stop", command.stderr)
            self.assertIn("pleat start", command.stderr)

    def test_manage_old_instance_after_native_directory_moves(self):
        binary = self.home / "pleat"
        built = ROOT / "target/release/pleat"
        shutil.copy2(built if built.exists() else ROOT / "pleat", binary)
        shutil.copytree(ROOT / "config", self.home / "config")
        legacy = shutil.copytree(ROOT / "ui", self.home / "native")
        layout = self.home / "layout.yaml"
        layout.write_text("islands: []")
        self.env.update(PLEAT_EXECUTABLE=str(binary), PLEAT_SNAPSHOT=json.dumps(snapshot(layout, self.env)))
        host = self.start("qs", "-n", "-p", legacy)
        self.wait_for(lambda: subprocess.run(
            ["qs", "ipc", "--pid", str(host.pid), "call", "pleat", "status"],
            env=self.env, capture_output=True, timeout=3).stdout.startswith(b"{"))
        legacy.rename(self.home / "ui")

        def run(action):
            return subprocess.run([binary, action], env=self.env, text=True, capture_output=True, timeout=4)

        self.assertEqual(json.loads(run("status").stdout)["config"]["path"], str(layout))
        run("reload").check_returncode()
        for action in ("start", "run"):
            blocked = run(action)
            self.assertNotEqual(blocked.returncode, 0)
            self.assertIn("pleat stop", blocked.stderr)
        run("stop").check_returncode()
        host.wait(timeout=4)


class FirstLaunchTest(SwayTest):
    def test_installed_bar_and_checkout_share_migrated_sessions(self):
        legacy = self.home / ".local/state/quickshell/by-shell/old"
        legacy.mkdir(parents=True)
        timer = dict(preset=30, total=30000, remaining=30000, deadline=1)
        watch = dict(elapsed=9000, started=0, laps=[4000])
        for name, session in [("timer", timer), ("stopwatch", watch)]:
            encoded = json.dumps(json.dumps(session, separators=(",", ":")))
            (legacy / f"time-{name}-{name}.ini").write_text(f"[General]\nsession={encoded}\n")
        layout = self.home / "layout.yaml"
        layout.write_text("islands: [{widgets: [timer, stopwatch]}]")
        notify = self.home / "notify-send"
        notify.write_text('#!/bin/sh\necho finished >> "$HOME/notices"\n')
        notify.chmod(0o755)
        self.env["PATH"] = f"{self.home}:{self.env['PATH']}"
        subprocess.run([ROOT / "pleat", "install"], env=self.env, check=True, capture_output=True)

        def active():
            result = subprocess.run(["qs", "ipc", "--pid", str(host.pid), "call", "pleat", "status"],
                                    env=self.env, capture_output=True, timeout=3)
            if result.returncode == 0:
                return [w["id"] for w in json.loads(result.stdout)["widgets"] if w["active"]]

        notices = self.home / "notices"
        for binary in [self.home / ".local/bin/pleat", ROOT / "pleat"]:
            host = self.start(binary, "--config", layout)
            self.wait_for(lambda: active() == ["stopwatch"])
            self.wait_for(notices.exists)
            host.terminate()
            host.wait(timeout=5)
            self.assertEqual(notices.read_text(), "finished\n")
        saved = (self.home / ".local/state/pleat/timer/timer.ini").read_text()
        self.assertEqual(json.loads(json.loads(saved.split("session=")[1]))["deadline"], 0)

    def test_first_edit_switches_from_bundled_layout_without_restarting(self):
        def run(*args):
            return subprocess.check_output([ROOT / "pleat", *args], cwd=self.home,
                                           env=self.env, text=True, timeout=5)

        def state():
            result = subprocess.run([ROOT / "pleat", "status"], cwd=self.home, env=self.env,
                                    capture_output=True, text=True, timeout=5)
            if result.returncode == 0:
                return json.loads(result.stdout)

        self.env["EDITOR"] = "/bin/true"
        host = self.start("./pleat")
        initial = self.wait_for(state)
        self.assertEqual(initial["config"]["path"], str(ROOT / "config/pleat.yaml"))
        layout = self.home / ".config/pleat/pleat.yaml"
        self.assertFalse(layout.exists())
        layout.parent.mkdir(parents=True, exist_ok=True)
        layout.write_text("islands: [")
        rejected = subprocess.run([ROOT / "pleat", "reload"], env=self.env, text=True,
                                  capture_output=True, check=True, timeout=6)
        self.assertIn("Could not reload ~/.config/pleat/pleat.yaml", rejected.stderr)
        self.assertEqual(state()["config"]["path"], initial["config"]["path"])
        self.assertEqual(state()["config"]["revision"], initial["config"]["revision"])
        layout.unlink()
        run("edit")
        self.wait_for(lambda: state()["config"]["path"] == str(layout))
        layout.write_text("islands: [{widgets: [audio]}]")
        self.wait_for(lambda: [w["id"] for w in state()["widgets"]] == ["audio"])
        run("stop")
        host.wait(timeout=4)

    def test_installed_command_owns_its_bar_and_preserves_the_layout(self):
        def run(*args):
            return subprocess.run(args, cwd=self.home, env=self.env,
                                  text=True, capture_output=True, timeout=5)

        self.env["PATH"] = f"{self.home}/.local/bin:{self.env['PATH']}"
        run(ROOT / "pleat", "install").check_returncode()
        run("pleat", "init").check_returncode()
        layout = self.home / ".config/pleat/pleat.yaml"
        layout.write_text("islands: [{widgets: [audio]}]")
        starts = [subprocess.Popen(["pleat", "start"], cwd=self.home, env=self.env,
                                   text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                  for _ in range(2)]
        replies = []
        for process in starts:
            stdout, stderr = process.communicate(timeout=6)
            self.assertEqual(process.returncode, 0, (stdout, stderr))
            replies.append(stdout)
        self.assertEqual(sum("Started Pleat" in reply for reply in replies), 1, replies)
        self.assertEqual(sum("already running" in reply for reply in replies), 1, replies)
        state = json.loads(run("pleat", "status").stdout)["config"]
        for option, value in [("--config", self.home / "missing.yaml"), ("--profile", "missing")]:
            invalid = run("pleat", "start", option, value)
            self.assertEqual(invalid.returncode, 1)
            self.assertIn("missing", invalid.stderr)
        repeated = run("pleat", "start")
        repeated.check_returncode()
        self.assertIn("already running", repeated.stdout)
        self.assertIn("~/.config/pleat/pleat.yaml", repeated.stdout)
        self.assertEqual(json.loads(run("pleat", "status").stdout)["config"], state)
        self.assertIn("pleat stop", run("pleat", "uninstall").stderr)
        run("pleat", "stop").check_returncode()
        self.wait_for(lambda: run("pleat", "status").returncode != 0)
        run("pleat", "uninstall").check_returncode()
        self.assertEqual(layout.read_text(), "islands: [{widgets: [audio]}]")
