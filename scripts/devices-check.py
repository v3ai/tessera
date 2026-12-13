#!/usr/bin/env python3
"""Validate packaging/devices/devices.yaml against the schema (see packaging/devices/README.md)."""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import devices_lib  # noqa: E402

FAMILIES = set("ABCDEF")
TIERS = {"full", "lite", "minimal", "unsupported"}
# Device status levels (docs/PORTING.md "Device status and testers").
STATUSES = {"planned", "builds", "boots", "usable", "supported", "unsupported"}
CONF = {"high", "medium", "low"}
CAMS = {"yes", "partial", "no", "unknown"}
CATS = {"main", "community", "testing", "archived", "none"}
SIDES = {"left", "right", "both", None}
ARCHS = {"aarch64", "armv7", "armhf", "armv4t", "x86_64"}
CUTS = {"none", "notch", "waterdrop", "punchhole", "pill", "other", None}
DRIVERS = {"freedreno", "panfrost", "panthor/panfrost", "etnaviv", "lima", "mali-blob",
           "powervr-none", "none", None}
TOP = ["id", "name", "vendor", "family", "soc", "arch", "gpu", "gpu_driver", "ram_mb", "panel",
       "cutout", "corner_radius_estimate", "volume_keys_side", "has_modem", "cameras_mainline",
       "pmos", "halium", "tier_guess", "status", "image", "kernel", "confidence", "notes", "sources"]


def check(doc):
    err = []
    if doc.get("schema_version") != 1:
        err.append("schema_version must be 1")
    devs = doc.get("devices")
    if not isinstance(devs, list) or not devs:
        return err + ["devices must be a non-empty list"]
    seen = set()
    for i, d in enumerate(devs):
        w = "devices[%d] (%s)" % (i, d.get("id"))

        def bad(m):
            err.append("%s: %s" % (w, m))

        miss = [k for k in TOP if k not in d]
        extra = [k for k in d if k not in TOP]
        if miss:
            bad("missing keys %s" % miss)
        if extra:
            bad("unknown keys %s" % extra)
        if miss:
            continue
        if not isinstance(d["id"], str) or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", d["id"]):
            bad("id must be a lowercase slug")
        if d["id"] in seen:
            bad("duplicate id")
        seen.add(d["id"])
        for k in ("name", "vendor"):
            if not isinstance(d[k], str) or not d[k]:
                bad("%s must be a non-empty string" % k)
        if d["family"] not in FAMILIES:
            bad("family must be one of A-F")
        if d["arch"] not in ARCHS:
            bad("arch %r not in %s" % (d["arch"], sorted(ARCHS)))
        if d["gpu_driver"] not in DRIVERS:
            bad("gpu_driver %r not in %s" % (d["gpu_driver"], sorted(x for x in DRIVERS if x)))
        for k in ("soc", "gpu"):
            if d[k] is not None and not isinstance(d[k], str):
                bad("%s must be string or null" % k)
        if d["ram_mb"] is not None and not (isinstance(d["ram_mb"], int) and 16 <= d["ram_mb"] <= 65536):
            bad("ram_mb must be int or null")
        p = d["panel"]
        if not isinstance(p, dict) or set(p) != {"width_px", "height_px", "diagonal_in"}:
            bad("panel needs width_px,height_px,diagonal_in")
        else:
            for k in ("width_px", "height_px"):
                if p[k] is not None and not isinstance(p[k], int):
                    bad("panel.%s must be int or null" % k)
            if p["diagonal_in"] is not None and not isinstance(p["diagonal_in"], (int, float)):
                bad("panel.diagonal_in must be number or null")
        c = d["cutout"]
        if not isinstance(c, dict) or set(c) != {"shape", "position"} or c["shape"] not in CUTS:
            bad("cutout needs shape (%s) and position" % sorted(x for x in CUTS if x))
        cr = d["corner_radius_estimate"]
        if cr is not None and not isinstance(cr, (int, float)):
            bad("corner_radius_estimate must be number (pt) or null")
        if d["volume_keys_side"] not in SIDES:
            bad("volume_keys_side must be left|right|both|null")
        if d["has_modem"] is not None and not isinstance(d["has_modem"], bool):
            bad("has_modem must be bool or null")
        if d["cameras_mainline"] not in CAMS:
            bad("cameras_mainline must be yes|partial|no|unknown")
        pm = d["pmos"]
        if not isinstance(pm, dict) or set(pm) != {"package", "category", "image", "dt_compatible", "notes"}:
            bad("pmos needs package,category,image,dt_compatible,notes")
        else:
            if pm["category"] not in CATS:
                bad("pmos.category invalid")
            if (pm["package"] is None) != (pm["category"] == "none"):
                bad("pmos.package null iff category none")
            img, comp = pm["image"], pm["dt_compatible"]
            if img is not None and not (isinstance(img, str) and re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", img)):
                bad("pmos.image must be a device name or null")
            if not isinstance(comp, list) or not all(isinstance(c, str) and "," in c for c in comp):
                bad("pmos.dt_compatible must be a list of 'vendor,board' strings")
            elif img is not None:
                if pm["package"] is None:
                    bad("pmos.image needs pmos.package")
                elif d["family"] == "A" and img != pm["package"][len("device-"):]:
                    bad("family A pmos.image must be the device package name without 'device-'")
                if d["family"] == "B" and (not comp or img != pm["package"][len("device-"):]
                                           or pm["category"] == "archived"):
                    bad("family B image must be the generic SoC package (not archived) with dt_compatible")
            if d["family"] == "B" and pm["category"] == "archived":
                bad("family B must not point at an archived per-phone package")
            if d["family"] == "A" and img is None and pm["package"]:
                bad("family A with a package needs pmos.image")
        h = d["halium"]
        if not isinstance(h, dict) or set(h) != {"available", "distros"} \
                or not isinstance(h["distros"], list) or h["available"] not in (True, False, None):
            bad("halium needs available (bool|null) and distros list")
        elif h["distros"] and h["available"] is not True:
            bad("halium.distros set but available is not true")
        if d["tier_guess"] not in TIERS:
            bad("tier_guess invalid")
        if d["family"] == "F" and d["tier_guess"] != "unsupported":
            bad("family F must be tier unsupported")
        if d["status"] not in STATUSES:
            bad("status must be one of %s" % ", ".join(sorted(STATUSES)))
        slug = r"[a-z0-9]+(-[a-z0-9]+)*"
        for k, base in (("image", "devices"), ("kernel", "kernel")):
            v = d[k]
            if v is not None and not (isinstance(v, str) and re.fullmatch(slug, v)
                                      and os.path.isdir(os.path.join(devices_lib.ROOT, "packaging", base, v))):
                bad("%s must be null or a directory below packaging/%s/" % (k, base))
        if (d["image"] is None) != (d["kernel"] is None):
            bad("image and kernel are both set or both null")
        if d["confidence"] not in CONF:
            bad("confidence invalid")
        if not isinstance(d["notes"], str):
            bad("notes must be string")
        elif d["confidence"] == "low" and not d["notes"]:
            bad("low confidence requires notes")
        if not isinstance(d["sources"], list) or not all(isinstance(s, str) for s in d["sources"]):
            bad("sources must be list of strings")
        if d["family"] in "AB" and isinstance(pm, dict) and pm.get("category") == "none" \
                and d["confidence"] != "low":
            bad("family A/B without a pmOS package must be confidence low")
    return err


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else devices_lib.DEFAULT_PATH
    doc = devices_lib.load(path)
    errs = check(doc)
    for e in errs:
        print("ERROR:", e)
    if errs:
        print("%d error(s)" % len(errs))
        return 1
    print("devices.yaml OK (%d devices)" % len(doc["devices"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
