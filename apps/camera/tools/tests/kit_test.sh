#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The phone kit (bench, calibrate, analyze_raw) against fake cam / gst-launch-1.0 binaries.
#   sh kit_test.sh <tools dir> [shell]
# Also checks syntax with sh -n (and busybox / shellcheck when installed).
set -u
tools="${1:?usage: $0 <apps/camera/tools> [shell]}"
sh_="${2:-sh}"
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/kit-test-XXXXXX")"
trap 'rm -rf "${tmp:?}"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
check() { # name, grep-pattern, file
    if grep -q -E "$2" "$3"; then ok "$1"; else bad "$1 (no '$2' in $3)"; fi
}

for s in fp4-camera-bench.sh fp4-camera-calibrate.sh fp4-camera-check.sh; do
    if sh -n "$tools/$s"; then ok "sh -n $s"; else bad "sh -n $s"; fi
    if command -v busybox >/dev/null 2>&1; then
        if busybox sh -n "$tools/$s" 2>/dev/null; then ok "busybox sh -n $s"; else bad "busybox sh -n $s"; fi
    fi
    if command -v shellcheck >/dev/null 2>&1; then
        if shellcheck -S warning -e SC2086,SC2155,SC2034,SC2016,SC3043 "$tools/$s" >"$tmp/sc.txt" 2>&1; then ok "shellcheck $s"
        else bad "shellcheck $s"; cat "$tmp/sc.txt"; fi
    fi
done

bin="$tmp/bin"
mkdir -p "$bin" "$tmp/state" "$tmp/home"
for n in cam gst-launch-1.0 gst-inspect-1.0 pidof; do
    ln -s "$here/fakecam.py" "$bin/$n"
done
chmod +x "$here/fakecam.py"
export PATH="$bin:$PATH" FAKE_STATE="$tmp/state" HOME="$tmp/home"

# ---- bench -------------------------------------------------------------------------------------
CAMS="1 2" DUR=6 CONV_FRAMES=30 SKIP_APP=1 "$sh_" "$tools/fp4-camera-bench.sh" "$tmp/bench" >"$tmp/bench.out" 2>&1 \
    && ok "bench exits 0" || { bad "bench exits 0"; cat "$tmp/bench.out"; }
r="$tmp/bench/results.txt"
if [ -f "$r" ]; then
    check "bench: report printed" "report: .*report.md" "$tmp/bench.out"
    check "bench: GPU ISP" "^cam1.isp=GPU" "$r"
    check "bench: cam first frame measured" "^cam1.cam.first_frame_ms=[0-9]+" "$r"
    check "bench: cam fps parsed" "^cam1.cam.fps=30" "$r"
    check "bench: gst fps" "^cam1.gst.full.fps=26.80" "$r"
    check "bench: dropped" "^cam1.gst.small.dropped=3" "$r"
    check "bench: gst first frame" "^cam1.gst.first_frame_ms=[0-9]+" "$r"
    check "bench: awb parse failure counted" "^cam1.awb_parse_fail=1" "$r"
    check "bench: tuning fallback named" "^cam1.tuning=.*(uncalibrated|imx582.yaml)" "$r"
    check "bench: helper missing named" "^cam1.helper=.*imx582" "$r"
    sf="$(sed -n 's/^cam1.conv.full.stable_frame=//p' "$r")"
    if [ -n "$sf" ] && [ "$sf" -ge 3 ] && [ "$sf" -le 12 ]; then ok "bench: converged at frame $sf"; else bad "bench: converged frame '$sf'"; fi
    check "bench: colour ratio" "^cam1.conv.full.final_g_over_r=0.9[0-9]" "$r"
    check "bench: report table" "^\| 1 \(imx582\) \| GPU \|" "$tmp/bench/report.md"
    check "bench: app skipped" "^app.run=skipped" "$r"
else
    bad "bench wrote no results.txt"
fi

# ---- calibrate ---------------------------------------------------------------------------------
"$sh_" "$tools/fp4-camera-calibrate.sh" -y --cameras "1" --keep 2 --settle 3 --out "$tmp/cal" >"$tmp/cal.out" 2>&1 \
    && ok "calibrate exits 0" || { bad "calibrate exits 0"; cat "$tmp/cal.out"; }
m="$tmp/cal/manifest.ini"
if [ -f "$m" ]; then
    check "calibrate: three captures" "^\[capture3\]" "$m"
    check "calibrate: format recorded" "^pixelformat = SRGGB10_CSI2P" "$m"
    check "calibrate: exposure recorded" "^exposure_us = 8000" "$m"
    check "calibrate: light recorded" "^light = warm" "$m"
    [ -f "$tmp/cal.tar.gz" ] || [ -f "$tmp/cal/../cal.tar.gz" ] && ok "calibrate: archive" || bad "calibrate: archive"
    n="$(ls "$tmp/cal"/cap2-cam1-daylight/frame-*.raw | wc -l)"
    [ "$n" = 2 ] && ok "calibrate: kept 2 frames" || bad "calibrate: kept $n frames"
    if python3 -c 'import numpy' 2>/dev/null; then
        python3 -I "$tools/analyze_raw.py" "$tmp/cal" >"$tmp/an.out" 2>&1 && ok "analyze_raw runs" || { bad "analyze_raw runs"; cat "$tmp/an.out"; }
        check "analyze: black level 64" "black level: 6[34]\." "$tmp/an.out"
        check "analyze: daylight gains" "R x 1\.9[0-9]+, B x 1\.[45][0-9]+" "$tmp/an.out"
        check "analyze: warm gains" "R x 1\.[01][0-9]+, B x 2\.[56][0-9]+" "$tmp/an.out"
    else
        echo "skip analyze (no numpy)"
    fi
else
    bad "calibrate wrote no manifest"
fi

[ "$fails" -eq 0 ] && { echo "all ok"; exit 0; }
echo "$fails failure(s)"
exit 1
