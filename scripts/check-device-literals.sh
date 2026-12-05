#!/bin/sh
# Device-literal guard (one codebase for every phone). Run by ctest as "legal.device_literals".
#
# Device differences live in DATA (modules/core/assets/devices/*.json profiles) and in runtime
# probes (DeviceCapabilities), never in `if (device == "...")` code. This counts, per non-test
# C++ / QML / JS file under modules/, shell/, apps/ and tools/, the literals that tie logic to one
# phone (comments are skipped: naming a phone as an example is fine):
#   - phone names and pmOS codenames      (Fairphone, FP4, PinePhone, Librem, OnePlus, enchilada, ...)
#   - SoC names                           (sm7225, msm8916, sdm845, rk3399, sun50i, imx8m, mt6xxx, ...)
#   - GPU models and drivers              (Adreno, FD619, Mali-G52, panfrost, lima, etnaviv, Vivante)
#   - camera sensor part numbers          (imx576, ov5640, s5k3l6, ...)
#   - the reference panel's numbers       (2340, 2.75, 1080x2340)
# Exempt: tests (*/tests/*), screenshots scenes (*/screens/*), the profiles themselves, and the one
# place whose job is to name GPU families: modules/core/src/devicecapabilities.cpp (the classifier
# behind the performance tier).
#
# Like legal.js_ratchet, the count of a file may only go down, and a file not in the baseline must
# have none. Baseline: scripts/device-literals-baseline.txt ("<count> <path>"). After removing some:
#     scripts/check-device-literals.sh --update
# Never raise it by hand: put the value in a device profile or derive it from a probe instead
# (docs/DEVICE.md). `--list` prints every match.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
BASE=scripts/device-literals-baseline.txt

NAMES='[Ff]airphone|\bFP[2-6]\b|\bfp[2-6]\b|[Pp]ine[Pp]hone|[Ll]ibrem|OnePlus|\boneplus|\benchilada\b|\bfajita\b|\bsargo\b|\bbonito\b|[Ss][Hh][Ii][Ff][Tt]6mq|\baxolotl\b|\bberyllium\b|[Rr]edmi|\bhammerhead\b|\bjudyln\b|[Xx]peria|[Ll]iberux'
SOCS='\b(sm|SM)[0-9]{4}\b|\b(msm|MSM)[0-9]{4}\b|\b(sdm|SDM)[0-9]{3}\b|\b(sc|SC)7180\b|\b(apq|APQ)[0-9]{4}\b|\b(rk|RK)3[0-9]{3}\b|\bsun[0-9]{1,2}i\b|\bimx8m|\b(mt|MT)6[0-9]{3}\b|[Ee]xynos'
GPUS='[Aa]dreno|[Ff]reedreno|\bFD[2-8][0-9]{2}\b|Mali-?[GT4][0-9]|\bpanfrost\b|\bpanthor\b|\blima\b|\betnaviv|[Vv]ivante'
SENSORS='\bimx[0-9]{3}\b|\bov[0-9]{4}\b|\bs5k[0-9][a-z0-9]+\b|\bhi[0-9]{3}\b|\bgc[0-9]{4}\b'
PANEL='\b2340\b|\b2\.75\b|1080x2340'
PATTERN="$NAMES|$SOCS|$GPUS|$SENSORS|$PANEL"

files() {
    find modules shell apps tools \( -name '*.cpp' -o -name '*.h' -o -name '*.qml' -o -name '*.js' \) \
        -not -path '*/tests/*' -not -path '*/screens/*' -not -path '*/build/*' \
        -not -path 'modules/core/assets/devices/*' -not -path 'modules/core/src/devicecapabilities.cpp' \
        | LC_ALL=C sort
}

# Code lines of a file: comment lines and trailing // comments removed.
code() {
    sed -e 's#^[[:space:]]*//.*$##' -e 's#^[[:space:]]*/\?\*.*$##' -e 's#[[:space:]]//.*$##' "$1"
}

current() {
    files | while read -r f; do
        n=$(code "$f" | grep -cE "$PATTERN" || true)
        if [ "$n" -gt 0 ]; then echo "$n $f"; fi
    done
}

if [ "${1:-}" = "--list" ]; then
    files | while read -r f; do
        code "$f" | grep -nE "$PATTERN" | sed "s#^#$f:#" || true
    done
    exit 0
fi

if [ "${1:-}" = "--update" ]; then
    tmp=$(mktemp)
    current > "$tmp"
    if [ -f "$BASE" ]; then
        bad=$(awk 'NR==FNR { old[$2] = $1; next } !($2 in old) || $1 > old[$2] { print }' "$BASE" "$tmp")
        if [ -n "$bad" ]; then
            echo "device_literals: --update only lowers the baseline; these files gained device literals:" >&2
            echo "$bad" >&2
            rm -f "$tmp"
            exit 1
        fi
    fi
    mv "$tmp" "$BASE"
    echo "device_literals: baseline updated ($(wc -l < "$BASE") files)"
    exit 0
fi

[ -f "$BASE" ] || { echo "device_literals: missing $BASE" >&2; exit 2; }
tmp=$(mktemp)
current > "$tmp"
fail=$(awk 'NR==FNR { old[$2] = $1; next } { lim = ($2 in old) ? old[$2] : 0; if ($1 > lim) print $2 ": " $1 " (allowed " lim ")" }' "$BASE" "$tmp")
lower=$(awk 'NR==FNR { now[$2] = $1; next } { n = ($2 in now) ? now[$2] : 0; if (n < $1) print $2 }' "$tmp" "$BASE")
rm -f "$tmp"
if [ -n "$fail" ]; then
    echo "device_literals: device-specific literals in code (put them in a device profile or a probe; docs/DEVICE.md):" >&2
    echo "$fail" >&2
    echo "  see them with: scripts/check-device-literals.sh --list" >&2
    exit 1
fi
if [ -n "$lower" ]; then
    echo "device_literals: clean; these files have fewer literals than the baseline, lower it with --update:"
    echo "$lower"
fi
echo "device_literals: clean"
