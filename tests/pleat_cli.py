"""Read the same CLI output as Quickshell, including failed validation attempts."""

import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULTS = ROOT / "config"


def snapshot(path):
    result = subprocess.run([ROOT / "pleat", "check", "--json", "--config", path],
                            capture_output=True, text=True, timeout=5)
    if not result.stdout:
        raise RuntimeError(result.stderr)
    data = json.loads(result.stdout)
    if result.returncode != int("error" in data):
        raise RuntimeError(f"Unexpected check status {result.returncode}: {data}")
    return data


def load(path):
    data = snapshot(path)
    if "error" in data:
        raise ValueError(data["error"])
    return data["config"]


def widgets(path):
    result = subprocess.run([ROOT / "pleat", "widgets", "--json", "--config", path],
                            capture_output=True, text=True, timeout=5)
    entries = json.loads(result.stdout)
    if result.returncode != int(any("error" in entry for entry in entries)):
        raise RuntimeError(f"Unexpected widgets status {result.returncode}: {entries}")
    return entries
