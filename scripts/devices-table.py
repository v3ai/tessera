#!/usr/bin/env python3
"""Generate docs/DEVICES.md from packaging/devices/devices.yaml."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import devices_lib  # noqa: E402

OUT = os.path.join(devices_lib.ROOT, "docs", "DEVICES.md")
PROFILES = os.path.join(devices_lib.ROOT, "modules", "core", "assets", "devices")
FAM = {"A": "own pmOS device package", "B": "pmOS generic SoC image", "C": "archived in pmOS",
       "D": "Halium-only / no pmOS package", "E": "mainline, non-pmOS", "F": "not feasible"}


def cell(s):
    return str(s).replace("|", "/")


def main():
    devs = devices_lib.load()["devices"]
    devs.sort(key=lambda d: (d["family"], d["name"].lower()))
    out = ["# Supported and planned devices", "",
           "Generated from `packaging/devices/devices.yaml` by `scripts/devices-table.py`; do not edit by hand.",
           "pmOS package is where the phone's kernel and definitions can be found in postmarketOS (reference for future ports; it does not decide what is built). Image is the directory in `packaging/devices/` that builds Vera's image for the phone, or none; Profile is the bundled device profile. Tier is a guess: full = modern GPU and 4 GB or more, "
           "lite = weak GPU or 1-3 GB, minimal = software rendering.", "", "Families:", ""]
    out += ["- **%s**: %s" % (k, v) for k, v in FAM.items()]
    out += ["", "| Name | Family | Tier | pmOS package | Image | Profile | Status | Confidence |", "|---|---|---|---|---|---|---|---|"]
    for d in devs:
        pk = d["pmos"]["package"]
        pk = "`%s` (%s)" % (pk, d["pmos"]["category"]) if pk else "none"
        img = "`%s`" % d["image"] if d["image"] else "none"
        prof = "`%s`" % d["id"] if os.path.exists(os.path.join(PROFILES, d["id"] + ".json")) else "-"
        out.append("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
            cell(d["name"]), d["family"], d["tier_guess"], pk, img, prof, d["status"], d["confidence"]))
    extra = os.path.join(devices_lib.ROOT, "packaging", "devices", "NOT-TRACKED.md")
    if os.path.exists(extra):
        with open(extra, encoding="utf-8") as f:
            out += ["", f.read().rstrip()]
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    print("wrote", OUT)


if __name__ == "__main__":
    main()
