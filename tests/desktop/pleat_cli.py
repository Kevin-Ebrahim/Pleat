"""Get the launch snapshot for an isolated Quickshell test."""

import json
import os
import subprocess
from pathlib import Path

ROOT = Path(os.environ.get("PLEAT_TEST_ROOT", Path(__file__).resolve().parents[2])).resolve()
DEFAULTS = ROOT / "config"


def snapshot(path, env=None):
    output = subprocess.check_output([ROOT / "pleat", "check", "--json", "--config", path],
                                     env=env, text=True, timeout=5)
    return json.loads(output)
