#!/usr/bin/env python3
"""Generate modules/core/assets/devices/<id>.json for every family A and B device in devices.yaml.

    python3 scripts/devices-profiles.py [--check]

Rerunnable and safe for hand edits. Every generated profile carries a "generated" list naming
the fields this script owns:

  - a field listed in "generated" is recomputed from devices.yaml on every run;
  - a field present in the file but NOT listed was edited by hand and is never touched (remove a
    name from "generated" when you tune that value); logical size and output scale are always
    derived from the effective (possibly hand-tuned) scale;
  - a field that is absent and not computable (unknown in devices.yaml) is simply omitted: the
    runtime fills missing fields from the auto-derived DRM/EDID profile;
  - a profile file without a "generated" key (fairphone-fp4.json) is fully hand-written and is
    skipped.

--check exits 1 when a rerun would change a file (CI drift check).

Estimation rules (all values are estimates, say so in "notes"; verify on hardware):
  scale        dpi/160 rounded to 0.25 when the logical width lands in 360..430 pt, else
               width_px/393 rounded to 0.25 (same as Session::deriveAutoProfile)
  cutout       sized in pt from the shape; x from the position; y 0 (punch-hole: 8)
  cornerRadius corner_radius_estimate when known, else omitted
  volume keys  side from devices.yaml, centre at 27.6 % of the logical height (FP4 ratio)
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import devices_lib  # noqa: E402

OUT_DIR = os.path.join(devices_lib.ROOT, "modules", "core", "assets", "devices")
ORDER = ["name", "displayName", "compatible", "tier", "physicalWidth", "physicalHeight", "scale",
         "logicalWidth", "logicalHeight", "outputScale", "cornerRadius", "cutout", "statusBarHeight",
         "volumeKeysSide", "volumeKeysCenterY", "homeIndicatorHeight", "notes"]


def round025(v):
    return math.floor(v * 4 + 0.5) / 4


def pick_scale(w, dpi):
    if dpi:
        s = min(4.0, max(1.0, round025(dpi / 160.0)))
        if 360 <= w / s <= 430:
            return s, "dpi"
    return min(4.0, max(1.0, round025(w / 393.0))), "width"


def cutout_for(shape, position, lw):
    """Cutout rectangle in pt (x, y, width, height) for the logical width lw, or None."""
    if shape in (None, "none"):
        return {"shape": "none", "x": 0, "y": 0, "width": 0, "height": 0}
    if shape == "notch":
        w, h, y = round(lw * 0.30), 30, 0
    elif shape == "waterdrop":
        w, h, y = round(lw * 0.125), 26, 0
    elif shape == "punchhole":
        w, h, y = 18, 18, 8
    elif shape == "pill":
        w, h, y = round(lw * 0.28), 22, 8
    else:
        w, h, y = round(lw * 0.20), 26, 0
    pos = position or "top-center"
    if "left" in pos:
        x = round(lw * 0.08)
    elif "right" in pos:
        x = lw - w - round(lw * 0.08)
    else:
        x = round((lw - w) / 2)
    return {"shape": shape, "x": x, "y": y, "width": w, "height": h}


def compute(d):
    """Fields computable from the census entry, plus the notes text."""
    f = {"name": d["id"], "displayName": d["name"], "tier": d["tier_guess"]}
    # Board strings only: the SoC entry (qcom,msm8916, ...) is shared by every phone on a generic
    # image and would make an unknown board look like this phone.
    board = [c for c in d["pmos"]["dt_compatible"] or [] if not c.startswith(devices_lib.SOC_VENDORS)]
    if board:
        f["compatible"] = board
    est = []
    p = d["panel"]
    if p["width_px"] and p["height_px"]:
        w, h = min(p["width_px"], p["height_px"]), max(p["width_px"], p["height_px"])
        f["physicalWidth"], f["physicalHeight"] = w, h
        dpi = math.hypot(w, h) / p["diagonal_in"] if p["diagonal_in"] else 0
        s, how = pick_scale(w, dpi)
        f["scale"] = s
        est.append("scale %g from %s (%s)" % (s, "%d dpi" % round(dpi) if how == "dpi" else "panel width",
                   "dpi/160" if how == "dpi" else "no usable dpi: width/393"))
        lw = round(w / s)
        shape = d["cutout"]["shape"]
        if shape is not None:
            f["cutout"] = cutout_for(shape, d["cutout"]["position"], lw)
            if shape != "none":
                est.append("%s cutout position and size" % shape)
        f["statusBarHeight"] = 44
        f["homeIndicatorHeight"] = 21
        if d["volume_keys_side"]:
            f["volumeKeysSide"] = d["volume_keys_side"]
            f["volumeKeysCenterY"] = round(round(h / s) * 0.276)
            est.append("volume key position")
    else:
        est.append("panel unknown: geometry left to the auto-derived DRM/EDID profile")
    cr = d["corner_radius_estimate"]
    if cr is not None:
        f["cornerRadius"] = cr
        est.append("corner radius")
    else:
        est.append("corner radius unknown (omitted)")
    f["notes"] = ("Generated from packaging/devices/devices.yaml by scripts/devices-profiles.py. "
                  "Estimated, verify on hardware: " + "; ".join(est) + ".")
    return f


def derive(f):
    """logical size / output scale from the effective scale and physical size."""
    if "scale" in f and "physicalWidth" in f:
        f["logicalWidth"] = round(f["physicalWidth"] / f["scale"])
        f["logicalHeight"] = round(f["physicalHeight"] / f["scale"])
        f["outputScale"] = int(math.ceil(f["scale"] - 1e-3))


def fmt(v):
    if isinstance(v, dict):
        return "{ " + ", ".join("%s: %s" % (json.dumps(k), fmt(x)) for k, x in v.items()) + " }"
    return json.dumps(v, ensure_ascii=False)


def render(prof):
    keys = [k for k in ORDER if k in prof] + [k for k in prof if k not in ORDER and k != "generated"]
    keys.append("generated")
    lines = ["    %s: %s" % (json.dumps(k), fmt(prof[k])) for k in keys]
    return "{\n" + ",\n".join(lines) + "\n}\n"


def build(d, old):
    new = compute(d)
    prof = {}
    gen = []
    owned = set(old.get("generated", [])) if old else None
    candidates = dict(new)
    # derived fields are generated unless hand-edited
    if "scale" in new and "physicalWidth" in new:
        tmp = dict(new)
        derive(tmp)
        candidates.update({k: tmp[k] for k in ("logicalWidth", "logicalHeight", "outputScale")})
    for k, v in candidates.items():
        if old is not None and k in old and k not in owned:
            prof[k] = old[k]  # hand-tuned: keep
        else:
            prof[k] = v
            gen.append(k)
    # hand-edited fields that are not computable any more stay as they are
    if old:
        for k, v in old.items():
            if k not in prof and k != "generated" and k not in owned:
                prof[k] = v
    if "scale" in prof and "physicalWidth" in prof:
        eff = dict(prof)
        derive(eff)
        for k in ("logicalWidth", "logicalHeight", "outputScale"):
            if k in gen:
                prof[k] = eff[k]
    prof["generated"] = [k for k in ORDER if k in gen]
    return prof


def main():
    check = "--check" in sys.argv
    devs = [d for d in devices_lib.load()["devices"] if d["family"] in "AB"]
    os.makedirs(OUT_DIR, exist_ok=True)
    changed = 0
    for d in devs:
        path = os.path.join(OUT_DIR, d["id"] + ".json")
        old = None
        if os.path.exists(path):
            with open(path, encoding="utf-8") as fh:
                old = json.load(fh)
            if "generated" not in old:
                print("skip (hand-written):", d["id"])
                continue
        text = render(build(d, old))
        cur = open(path, encoding="utf-8").read() if os.path.exists(path) else None
        if cur != text:
            changed += 1
            if not check:
                with open(path, "w", encoding="utf-8") as fh:
                    fh.write(text)
    print("%d profile(s) %s of %d" % (changed, "out of date" if check else "written", len(devs)))
    return 1 if check and changed else 0


if __name__ == "__main__":
    sys.exit(main())
