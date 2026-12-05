#!/usr/bin/env python3
"""Turn packaging/devices/devices.yaml into the list of images to build.

  scripts/devices-matrix.py [--file F] [--list | --json | --matrix] [--families AB] [--all-status]
                            [--arch aarch64[,armv7...]]

Selects the phones of the given families (default A and B, the ones with a postmarketOS
device package) whose status is not "unsupported", maps each to the pmbootstrap device
name (the pmOS package without its "device-" prefix: device-qcom-msm8916 -> qcom-msm8916;
several phones sharing a generic SoC image give one entry) and a tier: "lite" when the
smallest RAM among its phones is below 2048 MB, else "full".

The schema is read leniently so the census file can evolve. Top level: a list, or a
mapping with a "devices" key holding a list or an id-keyed mapping. Per entry:
  id, family (A..F), status, pmos.image (pmbootstrap device; null = no image), pmos.package (or pmos_package / pmos), ram_mb (or ram_gb,
  specs.ram_mb, specs.ram_gb), tier (explicit override).
Entries without a pmOS package fall back to the id.

--arch keeps only phones of those CPU architectures (the "arch" field; entries without one
are kept). The release workflow builds packages for aarch64 only, so it passes --arch aarch64.

--list prints "<device> <tier>" lines, --json an array, --matrix the GitHub Actions
matrix object {"include": [{"device": ..., "tier": ...}]}.
Exit status 2 when the file is missing or yields no devices.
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
    if isinstance(doc, dict):
        out = []
        for k, v in doc.items():
            if isinstance(v, dict):
                v = dict(v)
                v.setdefault("id", k)
                out.append(v)
        return out
    return [e for e in (doc or []) if isinstance(e, dict)]


def dig(e, *path):
    for p in path:
        if not isinstance(e, dict):
            return None
        e = e.get(p)
    return e


def pmos_device(e):
    # pmos.image is the pmbootstrap device to install (generic SoC image for family B);
    # present but null means "no image can be built yet".
    if isinstance(e.get("pmos"), dict) and "image" in e["pmos"]:
        img = e["pmos"]["image"]
        return str(img) if img else None
    pkg = dig(e, "pmos", "package") or e.get("pmos_package")
    if not pkg and isinstance(e.get("pmos"), str):
        pkg = e["pmos"]
    pkg = pkg or e.get("id")
    if not pkg:
        return None
    pkg = str(pkg)
    return pkg[len("device-"):] if pkg.startswith("device-") else pkg


def ram_mb(e):
    for path, mul in ((("ram_mb",), 1), (("specs", "ram_mb"), 1),
                      (("ram_gb",), 1024), (("specs", "ram_gb"), 1024)):
        v = dig(e, *path)
        if isinstance(v, (int, float)):
            return v * mul
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", default="packaging/devices/devices.yaml")
    ap.add_argument("--families", default="AB")
    ap.add_argument("--all-status", action="store_true", help="also include status unsupported")
    ap.add_argument("--arch", default="", help="comma-separated CPU architectures to keep (default: all)")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--list", action="store_true")
    g.add_argument("--json", action="store_true")
    g.add_argument("--matrix", action="store_true")
    a = ap.parse_args()
    try:
        with open(a.file) as f:
            doc = load(f)
    except OSError as err:
        print(f"devices-matrix: {err}", file=sys.stderr)
        return 2
    sel = {}
    for e in entries(doc):
        fam = str(e.get("family", "")).strip().upper()[:1]
        if fam not in a.families.upper():
            continue
        if not a.all_status and str(e.get("status", "")).lower() == "unsupported":
            continue
        arches = {x.strip() for x in a.arch.split(",") if x.strip()}
        if arches and e.get("arch") and str(e["arch"]) not in arches:
            continue
        dev = pmos_device(e)
        if not dev:
            continue
        s = sel.setdefault(dev, {"device": dev, "ram": None, "tier": e.get("tier")})
        r = ram_mb(e)
        if r is not None:
            s["ram"] = r if s["ram"] is None else min(s["ram"], r)
        if e.get("tier"):
            s["tier"] = e["tier"]
    out = []
    for dev in sorted(sel):
        s = sel[dev]
        tier = s["tier"] or ("lite" if s["ram"] is not None and s["ram"] < 2048 else "full")
        out.append({"device": dev, "tier": tier})
    if not out:
        print("devices-matrix: no devices selected", file=sys.stderr)
        return 2
    if a.list:
        for o in out:
            print(o["device"], o["tier"])
    elif a.matrix:
        print(json.dumps({"include": out}))
    else:
        print(json.dumps(out, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
