#!/usr/bin/env python3
"""Device profile invariants (ctest: devices.profiles).

Every modules/core/assets/devices/*.json parses, has plausible geometry, matches devices.yaml,
and every family A/B device that has a pmOS image has a profile."""
import glob
import json
import math
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import devices_lib  # noqa: E402

PROFILES = os.path.join(ROOT, "modules", "core", "assets", "devices")
TIERS = {"full", "lite", "minimal"}
SIDES = {"left", "right", "both"}
# Profiles that are not phones: "reference" holds the FP4 numbers for mock runs and tests.
NON_DEVICE = {"reference"}


def main():
    devs = {d["id"]: d for d in devices_lib.load()["devices"]}
    errs = []
    profiles = {}
    seen_compat = {}
    for path in sorted(glob.glob(os.path.join(PROFILES, "*.json"))):
        fn = os.path.basename(path)[:-5]
        try:
            with open(path, encoding="utf-8") as f:
                p = json.load(f)
        except ValueError as e:
            errs.append("%s: does not parse: %s" % (fn, e))
            continue
        profiles[fn] = p

        def bad(m, fn=fn):
            errs.append("%s: %s" % (fn, m))

        if p.get("name") != fn:
            bad("name %r != file name" % p.get("name"))
        if fn not in devs and fn not in NON_DEVICE:
            bad("id not in devices.yaml")
        if "tier" in p and p["tier"] not in TIERS:
            bad("tier %r" % p["tier"])
        if "compatible" in p and not (isinstance(p["compatible"], list) and p["compatible"]
                                      and all(isinstance(c, str) and "," in c for c in p["compatible"])):
            bad("compatible must be a non-empty list of vendor,board strings")
        d = devs.get(fn)
        if d and "compatible" in p:
            want = devices_lib.board_compatibles(d["pmos"]["dt_compatible"])
            if want and p["compatible"] != want:
                bad("compatible differs from the board strings of devices.yaml pmos.dt_compatible")
        for c in p.get("compatible", []):
            if c.startswith(devices_lib.SOC_VENDORS):
                bad("compatible %r names a SoC; list board strings only" % c)
            owner = seen_compat.setdefault(c.lower(), fn)
            if owner != fn:
                bad("compatible %r is also listed by %s" % (c, owner))
        if "generated" in p and not set(p["generated"]) <= set(p):
            bad("generated lists fields that are absent")
        if "logicalWidth" in p:
            lw, lh, sc = p["logicalWidth"], p.get("logicalHeight"), p.get("scale")
            if not 320 <= lw <= 430:
                bad("logicalWidth %s outside 320..430" % lw)
            if lh is None or lh <= lw:
                bad("logicalHeight %s must exceed logicalWidth" % lh)
            if not sc:
                bad("scale missing")
            else:
                if "physicalWidth" in p and abs(p["physicalWidth"] / sc - lw) > 1:
                    bad("logicalWidth != physicalWidth/scale")
                if "physicalHeight" in p and abs(p["physicalHeight"] / sc - lh) > 1:
                    bad("logicalHeight != physicalHeight/scale")
                if p.get("outputScale") != math.ceil(sc - 1e-3):
                    bad("outputScale %s != ceil(scale)" % p.get("outputScale"))
            c = p.get("cutout")
            if c and c.get("shape") not in (None, "none"):
                if c["x"] < 0 or c["x"] + c["width"] > lw or c["y"] < 0 or c["width"] <= 0 or c["height"] <= 0:
                    bad("cutout %s outside the %s pt wide screen" % (c, lw))
                if c["y"] + c["height"] > p.get("statusBarHeight", 44):
                    bad("cutout taller than the status bar")
            if "cornerRadius" in p and not 0 <= p["cornerRadius"] < lw / 4:
                bad("cornerRadius %s not in [0, width/4)" % p["cornerRadius"])
            if "volumeKeysSide" in p and p["volumeKeysSide"] not in SIDES:
                bad("volumeKeysSide %r" % p["volumeKeysSide"])
            if "volumeKeysCenterY" in p and not 0 < p["volumeKeysCenterY"] < lh:
                bad("volumeKeysCenterY outside the screen")
    for i, d in devs.items():
        if d["family"] in "AB" and d["pmos"]["image"] and i not in profiles:
            errs.append("%s: has a pmOS image but no profile" % i)
    if len(profiles) < 2:
        errs.append("suspiciously few profiles: %d" % len(profiles))
    for e in errs:
        print("ERROR:", e)
    print("%d profiles checked, %d error(s)" % (len(profiles), len(errs)))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
