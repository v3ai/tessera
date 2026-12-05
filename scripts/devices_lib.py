"""Shared loader for packaging/devices/devices.yaml.

The file is JSON-compatible YAML (valid JSON after the leading '#' comment
lines), so the stdlib json module reads it and no YAML library is needed.
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_PATH = os.path.join(ROOT, "packaging", "devices", "devices.yaml")


def load(path=DEFAULT_PATH):
    with open(path, encoding="utf-8") as f:
        lines = [ln for ln in f if not ln.lstrip().startswith("#")]
    return json.loads("".join(lines))
