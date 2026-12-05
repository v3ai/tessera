#!/usr/bin/env python3
# Checks packaging/pmos/libcamera: the software ISP tuning files for the Fairphone 4 sensors
# (imx582.yaml, imx576.yaml) against what libcamera 0.8's "softisp" IPA reads, the sensor
# helper / properties patches, and the APKBUILD (sources present, sha512sums current).
#
#   libcamera_tuning_test.py <packaging/pmos/libcamera>
#
# The YAML rules mirror libcamera v0.8.0 (src/ipa/softisp/softisp.cpp and algorithms/,
# src/ipa/libipa/{awb,awb_grey,ccm,agc,agc_mean_luminance,interpolator}.*): a top-level mapping
# with "version" and "algorithms", a list of one-key mappings named after registered
# algorithms; BlackLevel.blackLevel is read as int16 on a 16-bit scale; Awb.colourGains and
# Ccm.ccms are interpolator lists ("ct" plus a 2-vector / 3x3 matrix); Ccm must come after Awb
# (it reads the AWB colour temperature) and before Adjust (Adjust only offers Saturation when
# Ccm::init ran first). Exit 77 (skipped) when PyYAML is missing, after the checks that do not
# need it.
import hashlib
import os
import re
import sys

failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
    return cond


def apkbuild_checks(d):
    text = open(os.path.join(d, "APKBUILD"), encoding="utf-8").read()

    def var(name):
        m = re.search(r'^%s="([^"]*)"' % name, text, re.M)
        return m.group(1).split() if m else []

    tuning = var("_tuning_files")
    source = []
    for tok in var("source"):
        if tok == "$_tuning_files":
            source += tuning
        elif "://" in tok:
            continue  # the upstream tarball: checked by abuild
        else:
            source.append(tok)
    check("imx576.yaml" in tuning and "imx582.yaml" in tuning,
          "APKBUILD: imx576.yaml / imx582.yaml not in _tuning_files")
    for p in ("0003-", "0004-"):
        check(any(s.startswith(p) for s in source), "APKBUILD: no %s*.patch in source" % p)
    m = re.search(r"^pkgrel=(\d+)$", text, re.M)
    check(m and int(m.group(1)) >= 100,
          "APKBUILD: pkgrel must stay at pmaports' pkgrel + 100 (>= 100) to win in the local repo")
    sums = {}
    m = re.search(r'^sha512sums="([^"]*)"', text, re.M)
    for line in (m.group(1) if m else "").strip().splitlines():
        h, name = line.split()
        sums[name] = h
    for name in source:
        path = os.path.join(d, name)
        if not check(os.path.isfile(path), "APKBUILD: source %s missing" % name):
            continue
        h = hashlib.sha512(open(path, "rb").read()).hexdigest()
        check(sums.get(name) == h,
              "APKBUILD: sha512sum of %s is stale (regenerate the sha512sums block)" % name)
    extra = set(sums) - set(source) - {n for n in sums if n.endswith(".tar.gz")}
    check(not extra, "APKBUILD: sha512sums lists files not in source: %s" % sorted(extra))
    # build-local.sh copies the directory with a plain cp: no subdirectories.
    for e in os.listdir(d):
        check(not os.path.isdir(os.path.join(d, e)), "libcamera/%s: no subdirectories (cp -L)" % e)
    return tuning


def patch_checks(d):
    def read(prefix):
        names = [n for n in os.listdir(d) if n.startswith(prefix) and n.endswith(".patch")]
        return open(os.path.join(d, names[0]), encoding="utf-8").read() if names else ""

    helper = read("0004-")
    added = "\n".join(l[1:] for l in helper.splitlines() if l.startswith("+") and not l.startswith("+++"))
    for s in ("imx576", "imx582"):
        check('REGISTER_CAMERA_SENSOR_HELPER("%s"' % s in added, "0004: no helper registered for %s" % s)
    check("blackLevel_ = 4096;" in added, "0004: black level is not 64 at 10 bits (4096)")
    m = re.search(r"AnalogueGainLinear\{\s*(-?\d+),\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\s*\}", added)
    if check(m, "0004: no AnalogueGainLinear model"):
        m0, c0, m1, c1 = map(int, m.groups())

        def gain(code):
            return (m0 * code + c0) / (m1 * code + c1)

        # Drivers: IMX5{76,82}_ANA_GAIN_MIN 0, _MAX 978 (sm6350-mainline v7.3.0-sm6350).
        check(abs(gain(0) - 1.0) < 1e-9, "0004: gain(code 0) must be x1")
        check(abs(gain(978) - 22.26) < 0.01, "0004: gain(code 978) must be x22.26, got %.3f" % gain(978))
        check(all(gain(c + 1) > gain(c) for c in range(0, 978)), "0004: gain must grow with the code")
    props = read("0003-")
    for s in ("imx576", "imx582"):
        m = re.search(r'\+\t\t\{ "%s", \{\n((?:\+.*\n)*?)\+\t\t\} \},' % s, props)
        if not check(m, "0003: no properties entry for %s" % s):
            continue
        body = m.group(1)
        check(".unitCellSize = { 800, 800 }" in body, "0003: %s unit cell must be 0.8 um" % s)
        check(".exposureDelay = 2" in body and ".gainDelay = 2" in body,
              "0003: %s exposure and gain must share the grouped-hold delay of 2" % s)


ALGORITHMS = {"BlackLevel", "Awb", "Ccm", "Lsc", "Adjust", "Agc"}
KEYS = {
    "BlackLevel": {"blackLevel"},
    "Awb": {"algorithm", "colourGains"},  # "AwbMode" etc. only with algorithm: bayes
    "Ccm": {"ccms"},
    "Adjust": set(),
    "Agc": {"relativeLuminanceTarget", "AeConstraintMode", "AeExposureMode"},
}
UQ_2_8_MAX = 1023 / 256  # softisp AWB gains are UQ<2, 8>; libipa clamps to [1, this]


def is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def yaml_checks(d, name, yaml):
    path = os.path.join(d, name)
    raw = open(path, encoding="utf-8").read()
    check("%YAML 1.1" in raw and "\n---\n" in raw, "%s: needs the %%YAML 1.1 header and ---" % name)
    try:
        data = yaml.safe_load(raw)
    except yaml.YAMLError as e:
        check(False, "%s: not valid YAML: %s" % (name, e))
        return
    if not check(isinstance(data, dict), "%s: top level must be a mapping" % name):
        return
    check(set(data) <= {"version", "algorithms", "options"}, "%s: unknown top-level keys %s" % (name, sorted(data)))
    check(data.get("version") == 1, "%s: version must be 1" % name)
    algos = data.get("algorithms")
    if not check(isinstance(algos, list) and algos, "%s: algorithms must be a non-empty list" % name):
        return
    order = []
    params = {}
    for entry in algos:
        if not check(isinstance(entry, dict) and len(entry) == 1,
                     "%s: each algorithm is a one-key mapping, got %r" % (name, entry)):
            continue
        (algo, p), = entry.items()
        check(algo in ALGORITHMS, "%s: %s is not a softisp algorithm" % (name, algo))
        check(algo not in params, "%s: %s listed twice" % (name, algo))
        p = p or {}
        check(isinstance(p, dict), "%s: %s parameters must be a mapping" % (name, algo))
        unknown = set(p) - KEYS.get(algo, set(p))
        check(not unknown, "%s: %s: keys libcamera 0.8 does not read: %s" % (name, algo, sorted(unknown)))
        order.append(algo)
        params[algo] = p
    for a in ("BlackLevel", "Awb", "Adjust", "Agc"):
        check(a in params, "%s: %s missing" % (name, a))
    if all(a in params for a in ("Awb", "Ccm", "Adjust")):
        check(order.index("Awb") < order.index("Ccm") < order.index("Adjust"),
              "%s: order must be Awb, Ccm, Adjust (Ccm reads the AWB temperature; Adjust needs Ccm first)" % name)

    bl = params.get("BlackLevel", {}).get("blackLevel")
    if check(isinstance(bl, int) and 0 <= bl <= 32767, "%s: blackLevel must be an int16 (16-bit scale)" % name):
        check(bl == 64 << 6, "%s: blackLevel must be 64 at 10 bits = 4096, got %d" % (name, bl))
        check(bl >> 8 == 16, "%s: the soft ISP's 8-bit black level must be 16" % name)

    awb = params.get("Awb", {})
    check(awb.get("algorithm", "grey") == "grey", "%s: only grey-world AWB is configured (bayes needs AwbMode)" % name)
    gains = awb.get("colourGains")
    if check(isinstance(gains, list) and gains, "%s: Awb.colourGains must be a non-empty list" % name):
        cts = []
        for g in gains:
            ok = isinstance(g, dict) and set(g) == {"ct", "gains"} and isinstance(g["ct"], int) \
                and isinstance(g["gains"], list) and len(g["gains"]) == 2 and all(map(is_num, g["gains"]))
            if not check(ok, "%s: colourGains entry must be {ct: int, gains: [r, b]}: %r" % (name, g)):
                return
            cts.append(g["ct"])
            for v in g["gains"]:
                check(1.0 <= v <= UQ_2_8_MAX, "%s: AWB gain %s outside [1, %.3f]" % (name, v, UQ_2_8_MAX))
        check(cts == sorted(set(cts)) and 2500 <= cts[0] and cts[-1] <= 10000,
              "%s: colourGains ct must rise within libcamera's 2500..10000 K" % name)
        check(any(c <= 5000 for c in cts) and any(c >= 5000 for c in cts),
              "%s: colourGains must bracket 5000 K (the gains of the first frames)" % name)
        r = [g["gains"][0] for g in gains]
        b = [g["gains"][1] for g in gains]
        check(r == sorted(r) and b == sorted(b, reverse=True),
              "%s: red gain must rise and blue gain fall with colour temperature" % name)

    ccms = params.get("Ccm", {}).get("ccms") if "Ccm" in params else None
    if "Ccm" in params and check(isinstance(ccms, list) and ccms, "%s: Ccm.ccms must be a non-empty list" % name):
        for c in ccms:
            ok = isinstance(c, dict) and set(c) <= {"ct", "ccm", "offsets"} and isinstance(c.get("ct"), int) \
                and isinstance(c.get("ccm"), list) and len(c["ccm"]) == 9 and all(map(is_num, c["ccm"]))
            if not check(ok, "%s: ccms entry must be {ct: int, ccm: [9 numbers]}: %r" % (name, c)):
                continue
            if "offsets" in c:
                o = c["offsets"]
                check(isinstance(o, list) and len(o) == 3 and all(isinstance(v, int) and -32768 <= v <= 32767 for v in o),
                      "%s: CCM ct %d offsets must be 3 int16 values" % (name, c["ct"]))
            m = c["ccm"]
            for i in range(3):
                row = m[3 * i:3 * i + 3]
                check(abs(sum(row) - 1.0) < 0.005, "%s: CCM ct %d row %d sums to %.4f, not 1" % (name, c["ct"], i, sum(row)))
                # The documented claim: a mild matrix, not a guessed strong one.
                check(1.0 <= row[i] <= 1.5, "%s: CCM ct %d diagonal %.3f is not mild" % (name, c["ct"], row[i]))
                check(all(abs(v) <= 0.5 for j, v in enumerate(row) if j != i),
                      "%s: CCM ct %d row %d has a strong off-diagonal term" % (name, c["ct"], i))

    agc = params.get("Agc", {})
    t = agc.get("relativeLuminanceTarget")
    check(t is None or (is_num(t) and 0 < t < 1) or isinstance(t, list),
          "%s: Agc.relativeLuminanceTarget must be a number in (0, 1) or a Pwl" % name)


def main():
    d = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "libcamera")
    tuning = apkbuild_checks(d)
    patch_checks(d)
    try:
        import yaml
    except ImportError:
        yaml = None
    if yaml:
        for name in ("imx582.yaml", "imx576.yaml"):
            yaml_checks(d, name, yaml)
        # pmaports' own files must keep parsing too (we ship them in the same package).
        for name in tuning:
            try:
                yaml.safe_load(open(os.path.join(d, name), encoding="utf-8"))
            except Exception as e:  # noqa: BLE001
                check(False, "%s: %s" % (name, e))
    for f in failures:
        print("FAIL:", f)
    if failures:
        return 1
    if not yaml:
        print("SKIP: PyYAML missing, tuning files not parsed (APKBUILD and patch checks passed)")
        return 77
    print("PASS: libcamera tuning files, patches and APKBUILD")
    return 0


if __name__ == "__main__":
    sys.exit(main())
