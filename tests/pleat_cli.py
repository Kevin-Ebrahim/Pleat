"""Get the launch snapshot for an isolated Quickshell test."""

import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULTS = ROOT / "config"


def snapshot(path):
    output = subprocess.check_output([ROOT / "pleat", "check", "--json", "--config", path],
                                     text=True, timeout=5)
    return json.loads(output)
