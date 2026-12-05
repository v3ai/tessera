#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Stand-ins for `cam`, `gst-launch-1.0`, `gst-inspect-1.0` and `pidof`, for kit_test.sh.

Install by symlinking this file under those names into a directory on PATH. State (which light
the next calibrate capture shows) lives in $FAKE_STATE.
"""
import os
import sys
import time

NAME = os.path.basename(sys.argv[0])
STATE = os.environ.get("FAKE_STATE", "/tmp")
W, H = 64, 32
BLACK = 64


def bump(name):
    p = os.path.join(STATE, name)
    n = int(open(p).read()) if os.path.exists(p) else 0
    open(p, "w").write(str(n + 1))
    return n


def pack10(codes):
    out = bytearray()
    for i in range(0, len(codes), 4):
        g = codes[i:i + 4]
        out += bytes(c >> 2 for c in g)
        out.append(sum((c & 3) << (2 * k) for k, c in enumerate(g)))
    return bytes(out)


def raw_frame(light):
    # RGGB, daylight gains R 1.9 B 1.5, warm R 1.1 B 2.6; level 400 over black
    level = {"dark": 0, "daylight": 400, "warm": 400}[light]
    gains = {"dark": (1, 1), "daylight": (1.9, 1.5), "warm": (1.1, 2.6)}[light]
    rows = []
    for y in range(H):
        row = []
        for x in range(W):
            if y % 2 == 0 and x % 2 == 0:
                v = level / gains[0]
            elif y % 2 == 1 and x % 2 == 1:
                v = level / gains[1]
            else:
                v = level
            row.append(int(BLACK + v + ((x * 7 + y * 3) % 3) - 1))
        rows.append(pack10(row))
    return b"".join(rows)


def cam(argv):
    if "-h" in argv or "--help" in argv:
        print("Options:\n  -c, --camera\n  --metadata  Print the metadata for completed requests\n  -s, --stream role=raw")
        return 0
    if "-l" in argv:
        print("Available cameras:\n1: Internal back camera (/base/soc/cci/imx582@1a)\n"
              "2: Internal front camera (/base/soc/cci/imx576@10)")
        return 0
    cid = int(argv[argv.index("-c") + 1]) if "-c" in argv else 1
    if "-I" in argv:
        print("Camera %d properties\n  Stream formats:\n    4000x2256\n    2000x1128" % cid)
        return 0
    cap = [a for a in argv if a.startswith("--capture=")]
    n = int(cap[0].split("=")[1]) if cap else 10
    logf = os.environ.get("LIBCAMERA_LOG_FILE")
    if logf:
        with open(logf, "w") as f:
            f.write("[0:00:00.100] [1] DEBUG IPAModule ipa_module.cpp:1 Using tuning file /usr/share/libcamera/ipa/softisp/uncalibrated.yaml\n"
                    "[0:00:00.101] [1] WARN IPAProxy ipa_manager.cpp:2 Configuration file 'imx582.yaml' not found for IPA module 'softisp', falling back to 'uncalibrated.yaml'\n"
                    "[0:00:00.102] [1] ERROR CameraSensorHelper camera_sensor_helper.cpp:3 Failed to create camera sensor helper for imx582\n"
                    "[0:00:00.103] [1] ERROR Awb awb_grey.cpp:49 Failed to parse 'colourGains' parameter from tuning file\n"
                    "[0:00:00.104] [1] DEBUG SoftwareIsp software_isp.cpp:5 DebayerEGL: EGL context created\n")
    print("Using camera /base/soc/cci/imx582@1a as cam0", flush=True)
    time.sleep(0.4)
    fmt = "%dx%d-SRGGB10_CSI2P" % (W, H)
    raw = "role=raw" in " ".join(argv)
    files = [a.split("=", 1)[1] for a in argv if a.startswith("--file=")]
    light = ("dark", "daylight", "warm")[bump("cap") % 3] if files else "daylight"
    data = raw_frame(light) if files else b""
    for k in range(n):
        print("%d.%06d (%.2f fps) cam0-stream0 seq: %06d bytesused: %d  %s" % (1000 + k // 30, (k % 30) * 33333, 30.0 if k else 0.0, k, len(data), fmt if k == 0 else ""), flush=True)
        if "--metadata" in argv:
            print("\tExposureTime = 8000\n\tAnalogueGain = 2.5\n\tColourGains = [1.9, 1.5]", flush=True)
        if files:
            with open(files[0].replace("#", "%06d" % k), "wb") as f:
                f.write(data)
    if files and not raw:
        pass
    return 0


def gst_launch(argv):
    args = " ".join(argv)
    n = 1
    for a in argv:
        if a.startswith("num-buffers="):
            n = int(a.split("=")[1])
    loc = [a for a in argv if a.startswith("location=")]
    time.sleep(0.4)
    if loc:
        pattern = loc[0].split("=", 1)[1]
        w, h = 96, 54
        for k in range(n):
            # brightness and the red/blue balance settle with 0.6 per frame
            e = 0.6 ** k
            r = 40 + 80 * (1 - e) + 0
            g = 100 - 20 * e + 60 * (1 - e) * 0
            b = 70 + 25 * (1 - e)
            g = 110 - 10 * e
            px = bytes((int(r), int(g), int(b))) * (w * h)
            with open(pattern % k, "wb") as f:
                f.write(px)
            if "-m" in argv:
                print('Got message #%d from element "multifilesink0" (element): GstMultiFileSink, filename=(string)x, index=(int)%d, '
                      'timestamp=(guint64)%d, stream-time=(guint64)%d, running-time=(guint64)%d, duration=(guint64)33333333;'
                      % (k, k, 33333333 * k, 33333333 * k, 400000000 + 33333333 * k))
        return 0
    if "fpsdisplaysink" in args:
        time.sleep(2)
        print("/GstPipeline:pipeline0/GstFPSDisplaySink:fpsdisplaysink0: last-message = rendered: 120, dropped: 3, current: 27.50, average: 26.80", flush=True)
        return 0
    sys.stderr.write("0:00:00.300000000 123 0x1 LOG basesink gstbasesink.c:1 preroll buffer\n")
    return 0


def main():
    if NAME == "cam":
        return cam(sys.argv[1:])
    if NAME == "gst-launch-1.0":
        return gst_launch(sys.argv[1:])
    if NAME == "gst-inspect-1.0":
        return 0
    if NAME == "pidof":
        return 1
    return 2


sys.exit(main())
