"""Run the standalone widget preview beside a real bar on a private display."""

import json
import os
import select
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from .pleat_cli import ROOT
from .sway import SwayTest


SKILL = ROOT / "config/skills/pleat-widget"


def examples(guide, language):
    text = (SKILL / "references" / guide).read_text()
    return [block.split("```")[0] for block in text.split(f"```{language}\n")[1:]]


def terminal(test):
    master, slave = os.openpty()
    test.addCleanup(os.close, master)
    test.addCleanup(os.close, slave)
    return master, slave


def read_available(master):
    output = bytearray()
    while select.select([master], [], [], 0)[0]:
        output.extend(os.read(master, 4096))
    return output


class CreationTest(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {"HOME": str(self.home), "PATH": str(self.home)}

    def new(self, answers, *args, code=0):
        master, slave = terminal(self)
        if answers:
            os.write(master, answers)
        result = subprocess.run([ROOT / "pleat", "widget", "new", *args], cwd=self.home,
                                env=self.env, stdin=slave, stdout=slave, stderr=slave, timeout=5)
        output = read_available(master).decode()
        self.assertEqual(result.returncode, code, output)
        return output

    def test_skill_manifests_pass_standalone_validation(self):
        package = self.home / "sample"
        package.mkdir()
        for name in ("backup-status", "fetch-prs", "profile", "light"):
            helper = package / name
            helper.touch(mode=0o755)
        (package / "Panel.qml").touch()
        for guide in ("manifest.md", "activities.md"):
            manifests = examples(guide, "yaml")
            self.assertTrue(manifests, guide)
            for manifest in manifests:
                with self.subTest(guide=guide, manifest=manifest):
                    (package / "widget.yaml").write_text(manifest)
                    result = subprocess.run([ROOT / "pleat", "widget", "check", package],
                                            env=self.env, capture_output=True, text=True, timeout=5)
                    self.assertEqual(result.returncode, 0, result.stderr)

    def test_retries_invalid_answers_and_leaves_existing_widgets_alone(self):
        output = self.new(b"BadName\nreading-note\n0\nPoPuP\nmaybe\nNo\n")
        for description in ("reminder", "copy button", "dynamic island"):
            self.assertIn(description, output)
        self.assertIn("lowercase", output)
        self.assertIn("name or number", output)
        self.assertIn("yes or no", output)
        self.assertIn("pleat widget preview ~/reading-note", output)
        self.assertFalse((self.home / "BadName").exists())
        panel = self.home / "reading-note/Panel.qml"
        self.assertTrue(panel.is_file())
        panel.write_text("local edit")
        conflict = self.new(b"reading-note\n1\n", code=1)
        self.assertIn("already contains a widget", conflict)
        self.assertNotIn("Preview now?", conflict)
        self.assertEqual(panel.read_text(), "local edit")

    def test_defaults_and_end_of_input_before_and_after_creation(self):
        self.new(b"early\n\x04", code=1)
        self.assertFalse((self.home / "early").exists())
        self.new(b"late\n2\n\x04")
        self.assertTrue((self.home / "late/Panel.qml").is_file())
        self.new(b"reminder\n\n\n")
        self.assertIn("notify-send", (self.home / "reminder/widget.yaml").read_text())

    def test_failed_preview_keeps_the_created_widget(self):
        output = self.new(b"note\n2\ny\n", code=1)
        self.assertIn("Install Quickshell", output)
        self.assertIn("pleat widget preview ~/note", output)
        self.assertTrue((self.home / "note/Panel.qml").is_file())

    def test_background_job_does_not_prompt_or_stop_on_terminal_input(self):
        master, slave = terminal(self)
        # Keep the session leader in front and launch Pleat in its own process group.
        session = """
import os, subprocess, sys
os.login_tty(0)
job = subprocess.run([sys.argv[1], "widget", "new"], process_group=0, timeout=3)
sys.exit(job.returncode)
"""
        result = subprocess.run([sys.executable, "-c", session, ROOT / "pleat"],
                                cwd=self.home, env=self.env, stdin=slave, timeout=5)
        output = read_available(master)
        self.assertEqual(result.returncode, 2, output)
        self.assertNotIn(b"Widget name", output)
        self.assertIn(b"directory", output)

    def test_explicit_paths_and_redirected_streams_never_prompt(self):
        self.assertNotIn("Preview now?", self.new(b"", "explicit"))
        self.new(b"", "--template", "command", code=2)
        _, slave = terminal(self)
        # Keep the pipe open so a mistaken read would block instead of seeing EOF.
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        self.addCleanup(os.close, writer)
        for stdin, stdout in [(slave, subprocess.PIPE), (reader, slave)]:
            result = subprocess.run([ROOT / "pleat", "widget", "new"], cwd=self.home,
                                    env=self.env, stdin=stdin, stdout=stdout,
                                    stderr=subprocess.PIPE, timeout=5)
            self.assertEqual(result.returncode, 2)
            self.assertIn(b"directory", result.stderr)


class PreviewLaunchTest(unittest.TestCase):
    def test_missing_quickshell_exits_and_reports_the_launch_error(self):
        with tempfile.TemporaryDirectory() as home:
            path = Path(home) / "study.yaml"
            path.write_text("source: timer")
            result = subprocess.run([ROOT / "pleat", "widget", "preview", path],
                                    env={"HOME": home, "PATH": home}, capture_output=True,
                                    text=True, timeout=5)
            self.assertEqual(result.returncode, 1)
            self.assertIn("Install Quickshell", result.stderr)
            self.assertNotIn("Ready", result.stdout)


class WidgetTest(SwayTest):
    def cli(self, *args):
        return subprocess.check_output([ROOT / "pleat", *args], cwd=self.home, env=self.env,
                                       text=True, timeout=5)

    def status(self, process):
        if process.poll() is not None:
            self.fail((self.home / "test.log").read_text())
        result = subprocess.run(["qs", "ipc", "--pid", str(process.pid), "call", "pleat", "status"],
                                env=self.env, capture_output=True, text=True, timeout=5)
        return json.loads(result.stdout) if result.stdout.startswith("{") else {}

    def open_panel(self, preview, name):
        subprocess.run(["qs", "ipc", "--pid", str(preview.pid), "call", "pleat", "togglePopup", name],
                       env=self.env, check=True, timeout=3)

    def test_package_updates_refresh_helpers_without_restarting_the_bar(self):
        source = self.home / "reader"
        source.mkdir()
        manifest = source / "widget.yaml"
        manifest.write_text('icon: R\nstatus: [./read]\ninterval: 600\naction: ["true"]')
        helper = source / "read"
        helper.write_text("""#!/bin/sh
echo true > "$HOME/reader-result"
echo '{"enabled":true}'
""")
        helper.chmod(0o755)
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [books]}]\nwidgets: {books: {use: reader}}")
        self.cli("widget", "install", "reader", "--config", layout)
        main = self.start("./pleat", "--config", layout)
        self.wait_for(lambda: any(w["active"] for w in self.status(main).get("widgets", [])))
        helper.write_text(helper.read_text().replace("true", "false"))
        self.cli("widget", "update", "reader", "--config", layout)
        self.wait_for(lambda: self.status(main)["config"]["revision"] == 2)
        self.wait_for(lambda: (self.home / "reader-result").read_text().strip() == "false")
        self.wait_for(lambda: (self.status(main)["widgets"][0]["active"] is False
                               and not self.status(main)["widgets"][0]["failed"]))
        manifest.write_text(manifest.read_text().replace("icon: R", "icon: B"))
        self.cli("widget", "update", "reader", "--config", layout)
        self.wait_for(lambda: self.status(main)["widgets"][0]["icon"] == "B")
        self.assertFalse(self.status(main)["config"]["error"])

    def test_preview_keeps_ipc_and_osd_on_the_main_bar(self):
        palette = self.home / ".local/state/omarchy/current/theme/colors.toml"
        palette.parent.mkdir(parents=True)
        palette.write_text('accent = "#7766bb"')
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [timer]}]")
        main = self.start("./pleat", "--config", layout)
        self.wait_for(lambda: self.status(main).get("widgets"))
        osd = self.home / ("pleat-osd-" + self.env["WAYLAND_DISPLAY"])
        owner = self.wait_for(lambda: osd.exists() and osd.read_text())
        self.cli("widget", "new", "read", "--template", "popup")
        package = self.home / "read"
        panel = package / "Panel.qml"
        panel.write_text(panel.read_text().replace("id: panel", '''id: panel
    Component.onCompleted: console.log("PANEL", widget.spec.settings.message, widget.tones.accent)'''))
        self.env["PLEAT_PROFILE"] = "personal"
        preview = self.start("./pleat", "widget", "preview", package, "--verbose")
        self.wait_for(lambda: self.status(preview).get("widgets"))
        self.assertEqual([w["id"] for w in self.status(preview)["widgets"]], ["read"])
        self.assertEqual(json.loads(self.cli("status"))["config"]["path"], str(layout))
        self.assertEqual(osd.read_text(), owner)
        self.open_panel(preview, "read")
        log = self.home / "test.log"
        self.wait_for(lambda: "PANEL Time to read #7766bb" in log.read_text())
        manifest = package / "widget.yaml"
        source = manifest.read_text()
        manifest.write_text("label: [")
        self.wait_for(lambda: "widget.yaml" in self.status(preview)["config"]["error"])
        self.assertEqual(self.status(preview)["popup"], "read")
        self.wait_for(lambda: "1 │ label: [" in log.read_text())
        manifest.write_text("icon: R\npopup: {qml: Missing.qml}")
        self.wait_for(lambda: "2 │ popup: {qml: Missing.qml}" in log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 1)
        self.assertIn("missing popup", self.status(preview)["config"]["error"])
        manifest.write_text(source.replace("Time to read", "One more page"))
        self.wait_for(lambda: self.status(preview)["config"]["revision"] == 2)
        self.assertFalse(self.status(preview)["config"]["error"])
        panel.write_text(panel.read_text().replace("PANEL", "EDIT"))
        self.wait_for(lambda: "EDIT One more page #7766bb" in log.read_text())
        self.wait_for(lambda: "Still showing revision 1" in log.read_text())
        self.wait_for(lambda: "Recovered widget.yaml, revision 2" in log.read_text())
        self.wait_for(lambda: "Loaded Panel.qml, revision 3" in log.read_text())
        self.assertEqual(self.status(main)["config"]["revision"], 1)
        self.cli("stop")
        main.wait(5)
        self.assertIsNone(preview.poll())

    def test_manifest_preview_follows_package_replacement_and_later_edits(self):
        self.cli("widget", "new", "reading")
        package = self.home / "reading"
        manifest = package / "widget.yaml"
        preview = self.start("./pleat", "widget", "preview", manifest, "--verbose")
        self.wait_for(lambda: self.status(preview).get("widgets"))
        replacement = self.home / "replacement"
        replacement.mkdir()
        status = next(m for m in examples("manifest.md", "yaml") if "./fetch-prs" in m)
        response, = examples("manifest.md", "json")
        panel, = examples("panels.md", "qml")
        helper = replacement / "fetch-prs"
        helper.write_text("#!/bin/sh\ncat <<'JSON'\n" + response + "JSON\n")
        helper.chmod(0o755)
        # Load the documented panel through the same picker an author copies.
        (replacement / "Picker.qml").write_bytes((SKILL / "assets/Picker.qml").read_bytes())
        (replacement / "Inbox.qml").write_text(panel.replace(
            "PanelNote {", 'PanelNote { onTextChanged: console.log("COUNT", text)'))
        (replacement / "widget.yaml").write_text(status.replace("Panel.qml", "Picker.qml"))
        package.rename(self.home / "old")
        replacement.rename(package)
        self.wait_for(lambda: self.status(preview)["config"]["revision"] == 2)
        self.open_panel(preview, "reading")
        self.wait_for(lambda: "COUNT 1 open" in (self.home / "test.log").read_text())
        manifest.write_text("source: stopwatch")
        self.wait_for(lambda: self.status(preview)["config"]["revision"] == 3)

    def test_timer_preview_saves_and_restores_only_preview_state(self):
        path = self.home / "study.yaml"
        path.write_text("source: timer\npopup: {qml: Start.qml}")
        (self.home / "Start.qml").write_text("""
import QtQuick
Item {
    required property var widget
    implicitHeight: 32
    Component.onCompleted: widget.start()
}
""")
        state = self.home / ".local/state"
        preview = self.start("./pleat", "widget", "preview", path)
        self.wait_for(lambda: self.status(preview).get("widgets"))
        self.open_panel(preview, "study")
        self.wait_for((state / "pleat-preview/timer/study.ini").exists)
        self.assertFalse((state / "pleat/timer/study.ini").exists())
        preview.send_signal(signal.SIGINT)
        preview.wait(5)
        second = self.start("./pleat", "widget", "preview", path)
        self.wait_for(lambda: any(w["active"] for w in self.status(second).get("widgets", [])))

    def test_guided_preview_loads_activity_in_the_island(self):
        master, slave = terminal(self)
        preview = subprocess.Popen([ROOT / "pleat", "widget", "new"], cwd=self.home, env=self.env,
                                   stdin=slave, stdout=slave, stderr=self.log)
        self.addCleanup(preview.wait, 5)
        self.addCleanup(preview.terminate)
        output = bytearray()

        def reported(message):
            output.extend(read_available(master))
            return message in output

        os.write(master, b"counter\n3\n")
        self.wait_for(lambda: reported(b"Preview now?"))
        activity = self.home / "counter/Tally.qml"
        activity.write_text(activity.read_text().replace("id: tally", """id: tally
    Component.onCompleted: console.log("ordinary message\\nReady, revision 999")"""))
        os.write(master, b"Yes\n")
        self.wait_for(lambda: reported(b"Ready, revision 1"))
        self.assertIn(b"Previewing Counter", output)
        self.assertNotIn(b"revision 999", output)
        self.assertNotIn("revision 999", (self.home / "test.log").read_text())
        self.wait_for(lambda: self.status(preview).get("activities", {}).get("shortcut") == "Add")
        state = self.status(preview)
        self.assertEqual(state["activities"]["left"]["current"], "counter")
        self.assertEqual(state["widgets"], [])
        self.assertFalse((self.home / ("pleat-osd-" + self.env["WAYLAND_DISPLAY"])).exists())

    def test_temporary_settings_survive_rejection_and_recovery(self):
        self.cli("widget", "new", "counter", "--template", "activity")
        package = self.home / "counter"
        manifest = package / "widget.yaml"
        saved = manifest.read_text()
        qml = package / "Tally.qml"
        session, = examples("activities.md", "qml")
        starter = qml.read_text().replace("property int count: 0", session)
        starter = starter.replace("function trigger() { count += increment }", "")
        qml.write_text(starter.replace("id: tally", '''id: tally
    readonly property var received: widget.spec.settings.increment
    onReceivedChanged: console.log("TYPE", typeof received, received)
    readonly property QtObject probe: QtObject {
        Component.onCompleted: Qt.callLater(() => {
            console.log("VALUES", tally.increment, tally.unit, tally.count)
            if (tally.unit === "rep" && !tally.count) tally.trigger()
            if (tally.unit === "mark") {
                tally.setCount(0)
                console.log("RESET", tally.count, tally.store.load({}).count)
            }
        })
    }'''))
        log = self.home / "test.log"
        preview = self.start("env", "-C", package, ROOT / "pleat", "widget", "preview", "--verbose",
                             "--set", "increment=7", "--set", "increment=5", "--set", "unit=rep")
        self.wait_for(lambda: self.status(preview).get("activities", {}).get("shortcut") == "Add")
        state = self.status(preview)
        self.assertEqual(state["activities"]["left"]["current"], "counter")
        self.assertEqual(state["widgets"], [])
        self.wait_for(lambda: "VALUES 5 rep" in log.read_text())
        manifest.write_text(saved.replace("max: 10", "max: 4"))
        self.wait_for(lambda: "integer from 1 to 4" in log.read_text())
        self.wait_for(lambda: "8 │   increment:" in log.read_text())
        self.assertIn("increment received 7", log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 1)
        # The earlier argument still has to pass even if the final value fits.
        manifest.write_text(saved.replace("max: 10", "max: 6"))
        self.wait_for(lambda: "integer from 1 to 6" in log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 1)
        manifest.write_text(saved.replace("unit:", "units:"))
        self.wait_for(lambda: "Unknown setting 'unit'" in log.read_text())
        state = self.status(preview)
        self.assertEqual(state["config"]["revision"], 1)
        self.assertEqual(state["activities"]["left"]["current"], "counter")
        manifest.write_text(saved)
        self.wait_for(lambda: "Recovered widget.yaml, revision 1" in log.read_text())
        # Reparse the same arguments against a different declaration.
        as_text = saved.replace("type: integer, default: 1, min: 1, max: 10",
                                'type: string, default: "1"')
        manifest.write_text(as_text)
        self.wait_for(lambda: "TYPE string 5" in log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 2)
        prior = log.read_text().count("TYPE number 5")
        manifest.write_text(saved)
        self.wait_for(lambda: log.read_text().count("TYPE number 5") > prior)
        self.assertEqual(self.status(preview)["config"]["revision"], 3)
        loads = log.read_text().count("VALUES 5 rep")
        qml.write_text(qml.read_text() + "\n")
        self.wait_for(lambda: log.read_text().count("VALUES 5 rep") > loads)
        preview.terminate()
        preview.wait(5)
        second = self.start("./pleat", "widget", "preview", package, "--verbose")
        self.wait_for(lambda: "RESET 0 0" in log.read_text())
        self.assertIn("VALUES 1 mark 5", log.read_text())
        self.assertIsNone(second.poll())
        self.assertEqual(manifest.read_text(), saved)
        self.assertFalse((self.home / ("pleat-osd-" + self.env["WAYLAND_DISPLAY"])).exists())

    def test_eager_activity_must_load_and_supply_its_interface_before_readiness(self):
        self.cli("widget", "new", "counter", "--template", "activity")
        package = self.home / "counter"
        activity = package / "Tally.qml"
        valid = activity.read_text()
        activity.write_text("import QtQuick\nItem { broken: ] }")
        preview = self.start("./pleat", "widget", "preview", package)
        log = self.home / "test.log"
        self.wait_for(lambda: "Could not load Tally.qml, revision 1" in log.read_text())
        self.assertEqual(self.status(preview)["activities"]["failed"], ["counter"])
        self.wait_for(lambda: "2 │ Item { broken:" in log.read_text())
        # The theme watcher can see state directories appear during a save.
        (self.home / ".local/state").mkdir(parents=True, exist_ok=True)
        activity.write_text("import QtQuick\nItem { required property var widget }")
        self.wait_for(lambda: "needs a boolean active property" in log.read_text())
        self.assertEqual(self.status(preview)["activities"]["failed"], ["counter"])
        self.assertIn("Could not load Tally.qml, revision 2", log.read_text())
        activity.write_text("import QtQuick\nQtObject { required property var widget; property bool active: true }")
        self.wait_for(lambda: "Add needs a trigger() function" in log.read_text())
        self.assertNotIn("Ready, revision", log.read_text())
        manifest = package / "widget.yaml"
        source = manifest.read_text()
        manifest.write_text(source.replace("shortcut: Add", "shortcut: Count"))
        self.wait_for(lambda: "Count needs a trigger() function" in log.read_text())
        activity.write_text(valid)
        self.wait_for(lambda: "Ready, revision 5" in log.read_text())
        self.assertEqual(self.status(preview)["activities"]["left"]["current"], "counter")
        text = log.read_text()
        self.assertNotIn("Changed .local", text)
        self.assertEqual(text.count("Ready, revision"), 1)
        self.assertEqual(text.count("Loaded Tally.qml"), 1)
        self.assertLess(text.index("Loaded Tally.qml, revision 5"), text.index("Ready, revision 5"))

    def test_lazy_popup_reports_load_failure_only_when_opened(self):
        self.cli("widget", "new", "note", "--template", "popup")
        package = self.home / "note"
        panel = package / "Panel.qml"
        original = panel.read_text()
        manifest = package / "widget.yaml"
        manifest.write_text(manifest.read_text().replace("Panel.qml", "nested dir/Panel.qml"))
        panel = package / "nested dir/Panel.qml"
        panel.parent.mkdir()
        panel.write_text("import QtQuick\nItem { bad: ] }")
        self.env["QT_LOGGING_RULES"] = "qml.debug=false"
        preview = self.start("./pleat", "widget", "preview", package)
        log = self.home / "test.log"
        self.wait_for(lambda: "Ready, revision 1" in log.read_text())
        self.assertNotIn("Launching config", log.read_text())
        self.assertNotIn("Could not load Panel.qml", log.read_text())
        self.open_panel(preview, "note")
        self.wait_for(lambda: "Could not load Panel.qml" in log.read_text())
        self.wait_for(lambda: "2 │ Item" in log.read_text())
        self.assertEqual(self.status(preview)["config"]["error"], "")
        panel.write_text(original)
        self.wait_for(lambda: "Loaded Panel.qml, revision 2" in log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 2)
        panel.write_text("import QtQuick\nItem { broken: ] }")
        self.wait_for(lambda: "Could not load Panel.qml, revision 3" in log.read_text())
        self.wait_for(lambda: "2 │ Item { broken:" in log.read_text())
        panel.write_text("import QtQuick\nItem { again: ] }")
        self.wait_for(lambda: "Could not load Panel.qml, revision 4" in log.read_text())
        self.assertEqual(log.read_text().count("Could not load Panel.qml"), 3)
        panel.write_text(original)
        self.wait_for(lambda: "Loaded Panel.qml, revision 5" in log.read_text())
        self.assertNotIn("Accepted Panel.qml, revision 3", log.read_text())
        panel.write_text(original.replace("id: panel", """id: panel
    Component.onCompleted: { throw new Error("runtime example") }"""))
        self.wait_for(lambda: "Error: runtime example" in log.read_text())
        self.wait_for(lambda: "Loaded Panel.qml, revision 6" in log.read_text())
        self.wait_for(lambda: "│     Component.onCompleted:" in log.read_text())
        self.assertNotIn("Rejected", log.read_text())

    def test_unopened_popup_cannot_run_a_rejected_edit_as_the_previous_revision(self):
        self.cli("widget", "new", "note", "--template", "popup")
        package = self.home / "note"
        manifest = package / "widget.yaml"
        source = manifest.read_text()
        panel = package / "Panel.qml"
        (package / "Marker.qml").write_text("import QtQuick\nItem { Component.onCompleted: console.warn('EDIT RAN') }")
        self.env["QT_LOGGING_RULES"] = "qml.debug=false"
        preview = self.start("./pleat", "widget", "preview", package)
        log = self.home / "test.log"
        self.wait_for(lambda: "Ready, revision 1" in log.read_text())
        manifest.write_text("label: [")
        panel.write_text("import QtQuick\nItem { required property var widget; Marker {} }")
        self.wait_for(lambda: "Still showing revision 1" in log.read_text())
        self.open_panel(preview, "note")
        self.wait_for(lambda: "File changed since validation" in log.read_text())
        self.assertNotIn("EDIT RAN", log.read_text())
        self.assertNotIn("Loaded Panel.qml", log.read_text())
        self.assertEqual(self.status(preview)["config"]["revision"], 1)
        manifest.write_text(source)
        self.wait_for(lambda: "Recovered" in log.read_text())
        self.wait_for(lambda: "Loaded Panel.qml, revision 2" in log.read_text())
        self.wait_for(lambda: "EDIT RAN" in log.read_text())
        self.assertEqual(log.read_text().count("EDIT RAN"), 1)
