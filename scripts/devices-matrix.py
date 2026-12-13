#!/usr/bin/env python3
"""List the phones Vera builds an image for, from packaging/devices/devices.yaml.

  scripts/devices-matrix.py --images [DEVICE...] [--file F]

Prints the GitHub Actions matrix {"include": [{"device": ..., "kernel": ...}]}: one entry per
phone whose "image" key is set (the directory below packaging/devices/ that builds it), with
"kernel" (the directory below packaging/kernel/) next to it. Phones with status "unsupported" or
another CPU than aarch64 are left out. With DEVICE names, only those phones (an unknown name is an
error). Exit status 2 when the file is missing, a name is unknown, or nothing is selected.
"""
import argparse
import json
import sys

try:
    import yaml
except ImportError:  # devices.yaml is JSON-compatible YAML (packaging/devices/README.md)
    yaml = None


def load(f):
    if yaml:
        return yaml.safe_load(f)
    return json.loads("".join(l for l in f if not l.lstrip().startswith("#")))


def entries(doc):
    if isinstance(doc, dict) and "devices" in doc:
        doc = doc["devices"]
    return [e for e in (doc or []) if isinstance(e, dict)]


def image_of(e):
    """The image directory of a phone Vera builds, else None."""
    if not e.get("image") or str(e.get("status", "")).lower() == "unsupported":
        return None
    if e.get("arch", "aarch64") != "aarch64":
        return None
    return str(e["image"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", default="packaging/devices/devices.yaml")
    ap.add_argument("--images", nargs="*", metavar="DEVICE", required=True)
    a = ap.parse_args()
    try:
        with open(a.file) as f:
            doc = load(f)
    except OSError as err:
        print(f"devices-matrix: {err}", file=sys.stderr)
        return 2
    built = {image_of(e): e for e in entries(doc) if image_of(e)}
    unknown = [n for n in a.images if n not in built]
    if unknown:
        print(f"devices-matrix: no image for {', '.join(unknown)}", file=sys.stderr)
        return 2
    names = a.images or sorted(built)
    if not names:
        print("devices-matrix: no devices selected", file=sys.stderr)
        return 2
    print(json.dumps({"include": [{"device": n, "kernel": built[n].get("kernel")} for n in names]}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
