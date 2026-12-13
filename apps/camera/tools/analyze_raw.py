#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Black level and white balance from the frames fp4-camera-calibrate.sh captured.

Runs on the computer, not on the phone (needs numpy):

    python3 analyze_raw.py DIR [--json out.json] [--roi 0.5] [--ob-rows N]

DIR holds manifest.ini and the capture directories. The manifest says, per capture, which camera,
which light (dark = lens covered, daylight, warm), the pixel format and size. For every camera the
tool prints

  * the black level per Bayer channel (mean of the covered-lens frames; without them an estimate
    from the darkest pixels of the lit frames, marked "estimated"; with --ob-rows the mean of that
    many top rows if the sensor delivers optical black),
  * per light the mean channel values after black subtraction and the white balance gains
    G/R and G/B (grey card, centre ROI, clipped pixels left out), plus lens shading (corner to
    centre ratio),
  * numbers to put into the software ISP tuning file, as comments around a YAML skeleton.

Raw formats: Bayer 8/10/12 bit, MIPI CSI-2 packed (SBGGR10_CSI2P, ...) or unpacked in 16 bit
(SBGGR10, ...). Processed captures (XRGB8888, RGB888, ...) get a colour-ratio check only.
"""
import argparse
import configparser
import glob
import json
import os
import re
import sys

import numpy as np

CFA = {"BGGR": ("B", "Gb", "Gr", "R"), "GBRG": ("Gb", "B", "R", "Gr"),
       "GRBG": ("Gr", "R", "B", "Gb"), "RGGB": ("R", "Gr", "Gb", "B")}
# plane order of a 2x2 block: (0,0) (0,1) (1,0) (1,1)

# memory byte order of processed formats (DRM names, little endian)
PROCESSED = {"XRGB8888": ("B", "G", "R", "X"), "XBGR8888": ("R", "G", "B", "X"),
             "ARGB8888": ("B", "G", "R", "X"), "ABGR8888": ("R", "G", "B", "X"),
             "BGRX8888": ("X", "R", "G", "B"), "RGBX8888": ("X", "B", "G", "R"),
             "RGB888": ("B", "G", "R"), "BGR888": ("R", "G", "B")}


def parse_format(name):
    """('bayer', pattern, bits, packed) or ('rgb', order) or None."""
    m = re.match(r"^S([RGB]{4})(\d+)(_CSI2P|P)?$", name or "")
    if m:
        return ("bayer", m.group(1), int(m.group(2)), bool(m.group(3)))
    if name in PROCESSED:
        return ("rgb", PROCESSED[name])
    return None


def unpack_bayer(data, width, height, bits, packed, stride=None):
    """Raw bytes -> uint16 array (height, width) of sensor codes."""
    buf = np.frombuffer(data, dtype=np.uint8)
    if bits == 8 and not packed:
        stride = stride or width
        return buf[: stride * height].reshape(height, stride)[:, :width].astype(np.uint16)
    if not packed:
        stride = stride or width * 2
        rows = buf[: stride * height].reshape(height, stride)
        return rows[:, : width * 2].copy().view("<u2").reshape(height, width)
    if bits == 10:
        group, nbytes = 4, 5
    elif bits == 12:
        group, nbytes = 2, 3
    else:
        raise ValueError("packed %d-bit is not supported" % bits)
    need = (width // group) * nbytes
    stride = stride or need
    rows = buf[: stride * height].reshape(height, stride)[:, :need].reshape(height, width // group, nbytes)
    out = np.empty((height, width // group, group), dtype=np.uint16)
    if bits == 10:
        low = rows[:, :, 4].astype(np.uint16)
        for k in range(4):
            out[:, :, k] = (rows[:, :, k].astype(np.uint16) << 2) | ((low >> (2 * k)) & 3)
    else:
        low = rows[:, :, 2].astype(np.uint16)
        for k in range(2):
            out[:, :, k] = (rows[:, :, k].astype(np.uint16) << 4) | ((low >> (4 * k)) & 15)
    return out.reshape(height, width)


def planes(frame, pattern):
    """Dict channel -> 2D array of that Bayer channel (R, Gr, Gb, B)."""
    names = CFA[pattern]
    pos = ((0, 0), (0, 1), (1, 0), (1, 1))
    h, w = frame.shape
    h -= h % 2
    w -= w % 2
    return {n: frame[y:h:2, x:w:2] for n, (y, x) in zip(names, pos)}


def roi_slice(shape, frac):
    h, w = shape
    mh, mw = int(h * (1 - frac) / 2), int(w * (1 - frac) / 2)
    return slice(mh, h - mh), slice(mw, w - mw)


def load_frames(cap, base):
    """List of (frame, fmt-info) arrays for one manifest section."""
    fmt = parse_format(cap.get("pixelformat"))
    if fmt is None:
        raise ValueError("unknown pixel format %r" % cap.get("pixelformat"))
    width, height = int(cap["width"]), int(cap["height"])
    stride = int(cap["stride"]) if cap.get("stride", "").strip() else None
    files = sorted(glob.glob(os.path.join(base, cap["dir"], "frame-*.raw")))
    frames = []
    for path in files:
        with open(path, "rb") as f:
            data = f.read()
        if fmt[0] == "bayer":
            frames.append(unpack_bayer(data, width, height, fmt[2], fmt[3], stride))
        else:
            order = fmt[1]
            bpp = len(order)
            stride = stride or width * bpp
            arr = np.frombuffer(data, dtype=np.uint8)[: stride * height].reshape(height, stride)
            arr = arr[:, : width * bpp].reshape(height, width, bpp)
            frames.append(arr)
    return fmt, frames


def black_from_dark(frames, pattern, ob_rows=0):
    """Mean code per channel over all dark frames (optionally only the top ob_rows rows)."""
    acc = {}
    for fr in frames:
        src = fr[:ob_rows] if ob_rows else fr
        for n, p in planes(src, pattern).items():
            acc.setdefault(n, []).append(float(p.mean()))
    return {n: float(np.mean(v)) for n, v in acc.items()}


def black_estimate(frames, pattern, pct=0.05):
    """Darkest pixels of lit frames: a high estimate of the black level (noise lifts it)."""
    acc = {}
    for fr in frames:
        for n, p in planes(fr, pattern).items():
            # average 2x2 blocks first so one noisy pixel does not set the floor
            h, w = p.shape
            q = p[: h - h % 2, : w - w % 2].astype(np.float32)
            q = (q[0::2, 0::2] + q[1::2, 0::2] + q[0::2, 1::2] + q[1::2, 1::2]) / 4
            acc.setdefault(n, []).append(float(np.percentile(q, pct)))
    return {n: float(np.mean(v)) for n, v in acc.items()}


def analyse_light(frames, pattern, bits, black, roi):
    full = float((1 << bits) - 1)
    sums = {}
    clipped = 0.0
    corner = {}
    for fr in frames:
        pl = planes(fr, pattern)
        for n, p in pl.items():
            ys, xs = roi_slice(p.shape, roi)
            c = p[ys, xs].astype(np.float64)
            ok = c < full * 0.97
            clipped += 1.0 - float(ok.mean())
            val = c[ok] - black.get(n, 0.0)
            sums.setdefault(n, []).append(float(val.mean()) if val.size else 0.0)
            h, w = p.shape
            k = max(1, int(min(h, w) * 0.1))
            cs = [p[:k, :k], p[:k, -k:], p[-k:, :k], p[-k:, -k:]]
            corner.setdefault(n, []).append(float(np.mean([x.mean() for x in cs]) - black.get(n, 0.0)))
    mean = {n: float(np.mean(v)) for n, v in sums.items()}
    g = (mean["Gr"] + mean["Gb"]) / 2
    out = {"mean": mean, "G": g, "clipped_fraction": clipped / (4 * len(frames)),
           "level_fraction": g / full if full else 0.0}
    if mean["R"] > 0 and mean["B"] > 0:
        out["gain_r"] = g / mean["R"]       # multiply R by this
        out["gain_b"] = g / mean["B"]
        out["g_over_r"] = out["gain_r"]
        out["g_over_b"] = out["gain_b"]
    out["gr_over_gb"] = mean["Gr"] / mean["Gb"] if mean["Gb"] > 0 else None
    out["shading"] = {n: (float(np.mean(corner[n])) / mean[n] if mean[n] > 0 else None) for n in mean}
    return out


def analyse_processed(frames, order, roi):
    chans = {c: [] for c in order if c != "X"}
    for fr in frames:
        ys, xs = roi_slice(fr.shape[:2], roi)
        for k, c in enumerate(order):
            if c != "X":
                chans[c].append(float(fr[ys, xs, k].mean()))
    m = {c: float(np.mean(v)) for c, v in chans.items()}
    return {"mean": m, "g_over_r": m["G"] / m["R"] if m["R"] else None,
            "g_over_b": m["G"] / m["B"] if m["B"] else None}


def load_manifest(path):
    cp = configparser.ConfigParser(interpolation=None)
    cp.read(path)
    caps = []
    for sec in cp.sections():
        if sec.startswith("capture"):
            d = dict(cp[sec])
            d["section"] = sec
            caps.append(d)
    return dict(cp["kit"]) if cp.has_section("kit") else {}, caps


def analyse(base, roi=0.5, ob_rows=0):
    kit, caps = load_manifest(os.path.join(base, "manifest.ini"))
    result = {"kit": kit, "cameras": {}}
    by_cam = {}
    for cap in caps:
        by_cam.setdefault(cap["camera"], []).append(cap)
    for cam, items in by_cam.items():
        entry = {"sensor": items[0].get("sensor"), "camera_id": items[0].get("camera_id"), "lights": {},
                 "notes": []}
        loaded = {}
        for cap in items:
            if not cap.get("files", "").strip():
                entry["notes"].append("%s: no frames captured" % cap["section"])
                continue
            fmt, frames = load_frames(cap, base)
            loaded[cap["light"]] = (cap, fmt, frames)
        raw = {k: v for k, v in loaded.items() if v[1][0] == "bayer"}
        black, black_src = {}, None
        if "dark" in raw:
            cap, fmt, frames = raw["dark"]
            black = black_from_dark(frames, fmt[1])
            black_src = "dark frames (lens covered)"
        elif raw:
            cap, fmt, frames = next(iter(raw.values()))
            if ob_rows:
                black = black_from_dark(frames, fmt[1], ob_rows)
                black_src = "optical-black rows (top %d)" % ob_rows
            else:
                black = black_estimate(frames, fmt[1])
                black_src = "estimated from the darkest pixels (a high estimate; capture the dark step)"
        if black:
            bits = next(iter(raw.values()))[1][2]
            entry["black"] = {"source": black_src, "bits": bits, "codes": black,
                              "mean_code": float(np.mean(list(black.values())))}
            entry["black"]["scaled_8bit"] = entry["black"]["mean_code"] * 255.0 / ((1 << bits) - 1)
            entry["black"]["scaled_16bit"] = entry["black"]["mean_code"] * 65535.0 / ((1 << bits) - 1)
        for light, (cap, fmt, frames) in loaded.items():
            if light == "dark" and fmt[0] == "bayer":
                continue
            if fmt[0] == "bayer":
                res = analyse_light(frames, fmt[1], fmt[2], black, roi)
                res["kind"] = "raw"
            else:
                res = analyse_processed(frames, fmt[1], roi)
                res["kind"] = "processed"
            for k in ("exposure_us", "analogue_gain", "colour_gains", "colour_temperature"):
                res[k] = cap.get(k, "")
            entry["lights"][light] = res
            if res.get("clipped_fraction", 0) > 0.02:
                entry["notes"].append("%s: %.0f %% of the ROI is clipped; use less light or point at a darker card"
                                      % (light, 100 * res["clipped_fraction"]))
            if res.get("level_fraction", 1) < 0.05:
                entry["notes"].append("%s: very dark (%.1f %% of full scale); gains are noisy" % (light, 100 * res["level_fraction"]))
        result["cameras"][cam] = entry
    return result


def format_report(result):
    lines = []
    for cam, e in sorted(result["cameras"].items()):
        lines.append("== camera %s (%s) ==" % (cam, e.get("sensor")))
        b = e.get("black")
        if b:
            per = ", ".join("%s %.1f" % (n, v) for n, v in sorted(b["codes"].items()))
            lines.append("black level: %.1f of %d-bit codes  [%s]" % (b["mean_code"], b["bits"], per))
            lines.append("  source: %s" % b["source"])
            lines.append("  = %.1f on an 8-bit scale, %.0f on a 16-bit scale" % (b["scaled_8bit"], b["scaled_16bit"]))
        for light, r in sorted(e["lights"].items()):
            if r["kind"] == "raw":
                m = r["mean"]
                lines.append("%s: R %.1f  Gr %.1f  Gb %.1f  B %.1f (after black), clipped %.1f %%, exposure %s us, gain %s"
                             % (light, m["R"], m["Gr"], m["Gb"], m["B"], 100 * r["clipped_fraction"],
                                r["exposure_us"] or "?", r["analogue_gain"] or "?"))
                if "g_over_r" in r:
                    lines.append("  white balance gains: R x %.3f, B x %.3f  (G/R %.3f, G/B %.3f), Gr/Gb %.3f"
                                 % (r["gain_r"], r["gain_b"], r["g_over_r"], r["g_over_b"], r["gr_over_gb"] or 0))
                sh = r["shading"]
                lines.append("  lens shading, corner/centre: " + ", ".join(
                    "%s %.2f" % (n, v) for n, v in sorted(sh.items()) if v))
            else:
                lines.append("%s (processed stream): G/R %.3f, G/B %.3f  (about 1 after AWB on a grey card)"
                             % (light, r["g_over_r"] or 0, r["g_over_b"] or 0))
        for n in e["notes"]:
            lines.append("NOTE  " + n)
        lines.append("")
        lines.append("tuning values (match them to the field names of the tuning file in packaging/deb/libcamera/tuning):")
        if b:
            lines.append("  BlackLevel: blackLevel: %.0f      # 16-bit scale; 8-bit scale %.0f; raw %d-bit code %.0f"
                         % (b["scaled_16bit"], b["scaled_8bit"], b["bits"], b["mean_code"]))
        for light, r in sorted(e["lights"].items()):
            if "gain_r" in r:
                lines.append("  Awb (%s): colourGains: [%.3f, %.3f]   # R, B gain relative to G" % (light, r["gain_r"], r["gain_b"]))
        lines.append("")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("dir", help="directory with manifest.ini (an extracted calibration archive)")
    ap.add_argument("--json", help="also write the numbers here")
    ap.add_argument("--roi", type=float, default=0.5, help="central fraction of the frame to measure (default 0.5)")
    ap.add_argument("--ob-rows", type=int, default=0, help="treat this many top rows as optical black")
    args = ap.parse_args(argv)
    if not os.path.exists(os.path.join(args.dir, "manifest.ini")):
        print("no manifest.ini in %s" % args.dir, file=sys.stderr)
        return 2
    result = analyse(args.dir, args.roi, args.ob_rows)
    print(format_report(result))
    if args.json:
        with open(args.json, "w") as f:
            json.dump(result, f, indent=2)
    return 0


if __name__ == "__main__":
    sys.exit(main())
