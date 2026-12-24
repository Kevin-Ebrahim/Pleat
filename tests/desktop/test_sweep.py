"""Exercise the developer gallery against the same components as the release."""

import json
import shutil
import subprocess
from pathlib import Path

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class WidgetSweep(SwayTest):
    def test_content_extremes(self):
        layout = self.home / "layout.yaml"
        layout.write_text("islands: []")
        self.env.update(PLEAT_SNAPSHOT=json.dumps(snapshot(layout, self.env)), PLEAT_EXECUTABLE=str(ROOT / "pleat"))
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        shutil.copy(Path(__file__).with_name("sweep.qml"), shell / "shell.qml")
        host = self.start("qs", "-n", "-p", shell)

        def call(*args):
            return subprocess.run(["qs", "ipc", "--pid", str(host.pid), "call", "sweep", *args],
                                  env=self.env, text=True, capture_output=True, timeout=5)

        def ready():
            self.assertIsNone(host.poll(), (self.home / "test.log").read_text())
            result = call("geometry")
            return result.returncode == 0 and result.stdout.lstrip().startswith("[")

        self.wait_for(ready)
        cases = [(3, "8 threads"), (6, "128 threads"), (0, ""), (1, "1 thread"), (1000, "128 threads")]
        for mode, (count, threads) in enumerate(cases):
            for width in ("240", "320", "322", "800"):
                with self.subTest(width=width, mode=mode):
                    call("display", str(mode), width).check_returncode()
                    self.assertEqual(json.loads(call("geometry").stdout), [mode, count, threads, []])
        # Keep the controls below a wrapped reading or a changing VRAM total still.
        for width in ("240", "272"):
            call("display", "1", width).check_returncode()
            call("readings", "true").check_returncode()
            before = json.loads(call("heights").stdout)
            call("readings", "false").check_returncode()
            self.assertEqual(json.loads(call("heights").stdout), before)
        # Quickshell also logs host package and D-Bus warnings in this stream.
        self.assertNotRegex(
            (self.home / "test.log").read_text(),
            r"TypeError|ReferenceError|Binding loop|Cannot assign|Unable to assign|WARN.*\b(?:qml|js)\b",
        )
