"""Require complete desktop coverage in CI and release builds."""

import unittest
from pathlib import Path

suite = unittest.defaultTestLoader.discover(str(Path(__file__).resolve().parents[1]))
result = unittest.TextTestRunner(verbosity=2).run(suite)
if not result.testsRun or result.skipped:
    raise SystemExit("Desktop verification requires a nonempty run with no skips.")
raise SystemExit(not result.wasSuccessful())
