"""Run isolated Quickshell fixtures offscreen or on a private Sway display."""

import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from .pleat_cli import ROOT


@unittest.skipUnless(shutil.which("qs"), "requires Quickshell")
class OffscreenTest(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {
            "PATH": os.environ["PATH"], "HOME": str(self.home), "LANG": "C.UTF-8",
            "XDG_RUNTIME_DIR": str(self.home),
            "QT_QUICK_BACKEND": "software", "QT_QPA_PLATFORM": "offscreen",
        }


@unittest.skipUnless(shutil.which("sway"), "requires Sway")
class SwayTest(OffscreenTest):
    def start(self, *args):
        process = subprocess.Popen(args, cwd=ROOT, env=self.env, stdout=self.log, stderr=self.log)
        self.addCleanup(process.wait, 5)
        self.addCleanup(process.terminate)
        return process

    def ipc(self, method, *args):
        # The first status call can block while Quickshell loads the shell.
        return subprocess.run(["qs", "ipc", "--pid", str(self.host.pid), "call", "pleat", method, *args],
                              cwd=ROOT, env=self.env, capture_output=True, text=True,
                              timeout=5 if method == "status" else 3)

    def wait_for(self, predicate):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if result := predicate():
                return result
            time.sleep(0.05)
        self.fail(f"Timed out waiting for {predicate}\n{(self.home / 'test.log').read_text()}")

    def setUp(self):
        super().setUp()
        self.log = self.enterContext((self.home / "test.log").open("w"))
        self.env.update(WLR_BACKENDS="headless", WLR_RENDERER="pixman", QT_QPA_PLATFORM="wayland")
        sway = self.home / "sway.conf"
        sway.write_text("output HEADLESS-1 mode 1280x720\nxwayland disable\n")
        self.start("sway", "-c", sway)
        display = self.wait_for(lambda: next((p for p in self.home.glob("wayland-*") if p.is_socket()), None))
        self.env["WAYLAND_DISPLAY"] = display.name
