#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""analyze_raw.py against synthetic Bayer frames with a known black level and gains."""
import os
import sys
import tempfile
import unittest

try:
    import numpy as np
except ImportError:
    print("numpy missing: skipped")
    sys.exit(77)

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import analyze_raw as ar  # noqa: E402


def synth(pattern, bits, width, height, black, level, gains, rng, noise=2.0, vignette=0.0):
    """Frame of codes: black + level * channel scale (R/B = 1/gain, G = 1) + noise."""
    names = ar.CFA[pattern]
    frame = np.zeros((height, width), dtype=np.float64)
    yy, xx = np.mgrid[0:height, 0:width]
    r2 = ((yy - height / 2) / (height / 2)) ** 2 + ((xx - width / 2) / (width / 2)) ** 2
    shade = 1.0 - vignette * np.clip(r2 / 2, 0, 1)
    for n, (y, x) in zip(names, ((0, 0), (0, 1), (1, 0), (1, 1))):
        scale = {"R": 1.0 / gains[0], "B": 1.0 / gains[1]}.get(n, 1.0)
        frame[y::2, x::2] = (black + level * scale * shade)[y::2, x::2]
    frame += rng.normal(0, noise, frame.shape)
    return np.clip(np.rint(frame), 0, (1 << bits) - 1).astype(np.uint16)


def pack(frame, bits, packed):
    h, w = frame.shape
    if not packed:
        return frame.astype("<u2").tobytes()
    if bits == 10:
        g = frame.reshape(h, w // 4, 4)
        out = np.empty((h, w // 4, 5), dtype=np.uint8)
        out[:, :, :4] = g >> 2
        out[:, :, 4] = sum(((g[:, :, k] & 3) << (2 * k)) for k in range(4))
        return out.tobytes()
    g = frame.reshape(h, w // 2, 2)
    out = np.empty((h, w // 2, 3), dtype=np.uint8)
    out[:, :, :2] = g >> 4
    out[:, :, 2] = (g[:, :, 0] & 15) | ((g[:, :, 1] & 15) << 4)
    return out.tobytes()


def write_capture(base, idx, cam, light, pixfmt, frames_bytes, w, h, stride=None, kind="raw"):
    d = "cap%d-cam%d-%s" % (idx, cam, light)
    os.makedirs(os.path.join(base, d), exist_ok=True)
    names = []
    for k, b in enumerate(frames_bytes):
        name = "frame-%06d.raw" % k
        with open(os.path.join(base, d, name), "wb") as f:
            f.write(b)
        names.append(name)
    return ("[capture%d]\ncamera = %d\ncamera_id = /x/imx582\nsensor = imx582\nlight = %s\nkind = %s\n"
            "pixelformat = %s\nwidth = %d\nheight = %d\nstride = %s\ndir = %s\nfiles = %s\n"
            "exposure_us = 8000\nanalogue_gain = 2.0\n\n"
            % (idx, cam, light, kind, pixfmt, w, h, stride or "", d, " ".join(names)))


class Unpack(unittest.TestCase):
    def test_roundtrip(self):
        rng = np.random.default_rng(1)
        for bits, packed, w in ((10, True, 64), (10, False, 64), (12, True, 64), (8, False, 64)):
            fr = rng.integers(0, 1 << bits, (8, w)).astype(np.uint16)
            if bits == 8:
                fr = fr.astype(np.uint8).astype(np.uint16)
                data = fr.astype(np.uint8).tobytes()
            else:
                data = pack(fr, bits, packed)
            back = ar.unpack_bayer(data, w, 8, bits, packed)
            self.assertTrue((back == fr).all(), (bits, packed))

    def test_stride_padding(self):
        rng = np.random.default_rng(2)
        fr = rng.integers(0, 1024, (4, 32)).astype(np.uint16)
        rows = pack(fr, 10, True)
        padded = b"".join(rows[i * 40:(i + 1) * 40] + b"\0" * 24 for i in range(4))
        back = ar.unpack_bayer(padded, 32, 4, 10, True, stride=64)
        self.assertTrue((back == fr).all())


class Analyse(unittest.TestCase):
    def run_case(self, pattern, bits, packed, black, w=128, h=96, vignette=0.0):
        rng = np.random.default_rng(7)
        scale = (1 << bits) / 1024
        black = black * scale
        lights = {"daylight": (1.9, 1.5), "warm": (1.1, 2.6)}
        parts = ["[kit]\nversion = 1\n\n"]
        base = tempfile.mkdtemp()
        fmt = "S%s%d%s" % (pattern, bits, "_CSI2P" if packed else "")
        idx = 1
        dark = [pack(synth(pattern, bits, w, h, black, 0, (1, 1), rng), bits, packed) for _ in range(3)]
        parts.append(write_capture(base, idx, 0, "dark", fmt, dark, w, h))
        for light, g in lights.items():
            idx += 1
            fr = [pack(synth(pattern, bits, w, h, black, 400 * scale, g, rng, vignette=vignette), bits, packed)
                  for _ in range(3)]
            parts.append(write_capture(base, idx, 0, light, fmt, fr, w, h))
        with open(os.path.join(base, "manifest.ini"), "w") as f:
            f.write("".join(parts))
        res = ar.analyse(base)["cameras"]["0"]
        self.assertAlmostEqual(res["black"]["mean_code"], black, delta=0.6 * scale + 0.3)
        for light, g in lights.items():
            r = res["lights"][light]
            self.assertAlmostEqual(r["gain_r"], g[0], delta=0.03 * g[0], msg=light)
            self.assertAlmostEqual(r["gain_b"], g[1], delta=0.03 * g[1], msg=light)
        return res

    def test_10bit_packed_rggb(self):
        self.run_case("RGGB", 10, True, 64)

    def test_10bit_unpacked_bggr(self):
        self.run_case("BGGR", 10, False, 64)

    def test_10bit_gbrg_and_grbg(self):
        self.run_case("GBRG", 10, True, 42)
        self.run_case("GRBG", 10, True, 80)

    def test_12bit(self):
        self.run_case("RGGB", 12, True, 64)

    def test_vignette_reported(self):
        res = self.run_case("RGGB", 10, True, 64, vignette=0.4)
        shade = res["lights"]["daylight"]["shading"]["Gr"]
        self.assertLess(shade, 0.9)

    def test_black_estimate_without_dark(self):
        rng = np.random.default_rng(3)
        w, h = 256, 192
        base = tempfile.mkdtemp()
        fr = [pack(synth("RGGB", 10, w, h, 64, 400, (1.8, 1.4), rng, noise=1.5, vignette=0.9), 10, True)]
        m = "[kit]\nversion = 1\n\n" + write_capture(base, 1, 0, "daylight", "SRGGB10_CSI2P", fr, w, h)
        with open(os.path.join(base, "manifest.ini"), "w") as f:
            f.write(m)
        res = ar.analyse(base)["cameras"]["0"]
        self.assertIn("estimated", res["black"]["source"])
        # an upper bound: at or above the true black, below the lit level
        self.assertGreaterEqual(res["black"]["mean_code"], 63)
        self.assertLess(res["black"]["mean_code"], 64 + 400 * 0.5)

    def test_clipping_noted(self):
        rng = np.random.default_rng(4)
        base = tempfile.mkdtemp()
        fr = [pack(synth("RGGB", 10, 64, 64, 64, 2000, (1, 1), rng), 10, True)]
        with open(os.path.join(base, "manifest.ini"), "w") as f:
            f.write("[kit]\nversion = 1\n\n" + write_capture(base, 1, 0, "daylight", "SRGGB10_CSI2P", fr, 64, 64))
        res = ar.analyse(base)["cameras"]["0"]
        self.assertTrue(any("clipped" in n for n in res["notes"]))

    def test_processed_stream(self):
        base = tempfile.mkdtemp()
        w, h = 32, 32
        px = np.zeros((h, w, 4), dtype=np.uint8)
        px[:, :, 0], px[:, :, 1], px[:, :, 2] = 100, 130, 200   # memory B, G, R of XRGB8888
        with open(os.path.join(base, "manifest.ini"), "w") as f:
            f.write("[kit]\nversion = 1\n\n" + write_capture(base, 1, 0, "daylight", "XRGB8888", [px.tobytes()], w, h))
        r = ar.analyse(base)["cameras"]["0"]["lights"]["daylight"]
        self.assertAlmostEqual(r["g_over_r"], 130 / 200)
        self.assertAlmostEqual(r["g_over_b"], 130 / 100)

    def test_report_text(self):
        res = self.run_case("RGGB", 10, True, 64)
        text = ar.format_report({"cameras": {"0": res}})
        self.assertIn("white balance gains", text)
        self.assertIn("blackLevel", text)


if __name__ == "__main__":
    unittest.main()
