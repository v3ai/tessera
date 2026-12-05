#!/usr/bin/env bash
# Screenshot matrix: key shell screens on a representative set of device profiles.
#
#   scripts/shots-matrix.sh [out dir]      (default /tmp/tessera-shots-matrix)
#
# Env: BUILD=dir (default build), PROFILES="id id ..." to override the set,
#      BACKEND=xvfb|software (default: tessera-shot's auto), SHOT_SCALE=1 (PNG pixels per pt),
#      SHEET=path of the downscaled contact sheet to also write (e.g. docs/screens/profile-matrix.jpg).
#
# Output: <dir>/<profile>/<screen>.png, <dir>/index.html (contact sheet, one row per profile) and
# <dir>/sheet.jpg (all screens of all profiles in one image). Needs ImageMagick for the sheet.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
SHOT="$BUILD/bin/tessera-shot"
OUT="${1:-/tmp/tessera-shots-matrix}"
SCALE="${SHOT_SCALE:-1}"
[ -x "$SHOT" ] || { echo "no $SHOT - run scripts/build.sh first" >&2; exit 1; }

# smallest (360x640, 1.5), second 360x640 at 2.0, plain 411x823 at 1.75, notch 2.75, waterdrop 2.75,
# tallest punch-hole top-left (411x914, 1.75), punch-hole centre at scale 3, notch at scale 3.5
PROFILES="${PROFILES:-samsung-a3 xiaomi-wt88047 pine64-pinephone oneplus-enchilada fairphone-fp4 oneplus-billie2 fairphone-fp5 lg-judyln}"
SCREENS="lock home control-center notifications app-library keyboard settings"

declare -A STATE=(
    [lock]='{"locked":true}'
    [home]='{"locked":false}'
    [control-center]='{"locked":false,"ccOpen":true,"ccProgress":1}'
    [notifications]='{"locked":false,"ncOpen":true,"ncProgress":1,"ncShown":1}'
    [app-library]='{"locked":false,"appLibraryOpen":true}'
    [keyboard]='{"locked":false,"searchOpen":true}'
    [settings]='{"locked":false}'
)
KBSCRIPT='[{"js":"Registry.object(\"slot.keyboard\").previewVisible = true"},{"wait":700}]'

args=(--scale "$SCALE" --show-cutout)
[ -n "${BACKEND:-}" ] && args+=(--backend "$BACKEND")

mkdir -p "$OUT"
fail=0
for p in $PROFILES; do
    mkdir -p "$OUT/$p"
    for s in $SCREENS; do
        extra=()
        [ "$s" = keyboard ] && extra=(--script "$KBSCRIPT")
        [ "$s" = settings ] && extra=(--windows settings)
        if ! "$SHOT" "${args[@]}" --device "$p" --state "${STATE[$s]}" "${extra[@]}" \
                --out "$OUT/$p/$s.png" 2>"$OUT/$p/$s.log"; then
            echo "FAILED: $p $s (see $OUT/$p/$s.log)" >&2
            fail=1
        fi
    done
    echo "rendered $p"
done

{
    echo '<!doctype html><meta charset="utf-8"><title>Vera screenshot matrix</title>'
    echo '<style>body{font:13px sans-serif;background:#222;color:#ddd}h2{margin:18px 0 4px}'
    echo '.row{display:flex;gap:8px;align-items:flex-start;overflow-x:auto}figure{margin:0}'
    echo 'img{height:520px;border:1px solid #444}figcaption{text-align:center}</style>'
    for p in $PROFILES; do
        echo "<h2>$p</h2><div class=row>"
        for s in $SCREENS; do
            echo "<figure><img src=\"$p/$s.png\" alt=\"$p $s\"><figcaption>$s</figcaption></figure>"
        done
        echo "</div>"
    done
} >"$OUT/index.html"

if command -v montage >/dev/null 2>&1; then
    rows=()
    for p in $PROFILES; do
        files=()
        for s in $SCREENS; do files+=("$OUT/$p/$s.png"); done
        # every phone in a 300x640 cell so rows line up whatever the profile size
        montage "${files[@]}" -tile 7x1 -geometry 300x640+4+4 -gravity north -background '#202020' \
            "$OUT/row-$p.png"
        rows+=("$OUT/row-$p.png")
    done
    montage "${rows[@]}" -tile 1x -geometry +0+0 -background '#202020' "$OUT/sheet-full.png"
    convert "$OUT/sheet-full.png" -resize 1800x -quality 72 "$OUT/sheet.jpg"
    [ -n "${SHEET:-}" ] && cp "$OUT/sheet.jpg" "$SHEET"
fi
echo "matrix in $OUT (index.html${SHEET:+, sheet $SHEET})"
exit $fail
