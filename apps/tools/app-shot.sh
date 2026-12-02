#!/usr/bin/env bash
# Headless screenshot of a Tessera app, so you can look at your UI (Read the PNG).
#
#   apps/tools/app-shot.sh <app> <out.png> [options]
#
#   <app>            directory name under apps/ (kitgallery, notes, ...)
#   --dark           dark appearance (TESSERA_KIT_DARK=1)
#   --script JSON    steps played before the final grab; JSON text or @file.json. Steps:
#                      {"wait":ms} {"tap":[x,y]} {"longpress":[x,y],"ms":700}
#                      {"drag":{"from":[x,y],"to":[x,y],"ms":300,"release":true}}
#                      {"scroll":{"at":[x,y],"dy":-300}} {"type":"text"} {"key":"Return"}
#                      {"set":{"objectName":"n","property":"p","value":v}}
#                      {"call":{"objectName":"n","method":"fn","args":[..]}}
#                      {"expect":{"objectName":"n","property":"p","value":v}}   (exit 6 if false)
#                      {"shot":"extra.png"}  (relative to the output directory)
#   --gl             GL renderer on a private Xvfb (real blur/effects) instead of the software one
#   --phone          as on the phone: the app edge to edge (393x851) with the shell's safe-area
#                    insets (TESSERA_SAFE_AREA=44,0,34,0) and the status bar + home indicator drawn
#                    over it in the style the app reports
#   --size WxH       window size in points (default 393x807, the app area of the phone)
#   --scale N        pixel ratio of the PNG (default 2)
#   --delay MS       settle time before the script (default 700)
#
# Coordinates are window points (0,0 = top left of the app). Env: BUILD=dir (default build).
# Exit status: 0 ok, 2 bad script/IO, 3 app failed to load, 6 an expectation failed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
APP="${1:-}"
OUT="${2:-}"
[ -n "$APP" ] && [ -n "$OUT" ] || { sed -n '2,25p' "$0"; exit 2; }
shift 2

GL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --dark) export TESSERA_KIT_DARK=1; shift ;;
        --script) export TESSERA_APP_SHOT_SCRIPT="$2"; shift 2 ;;
        --gl) GL=1; shift ;;
        --phone)
            export TESSERA_APP_SHOT_SIZE="${TESSERA_APP_SHOT_SIZE:-393x851}"
            export TESSERA_SAFE_AREA="${TESSERA_SAFE_AREA:-44,0,34,0}"
            export TESSERA_APP_SHOT_CHROME=1
            shift ;;
        --size) export TESSERA_APP_SHOT_SIZE="$2"; shift 2 ;;
        --scale) export TESSERA_APP_SHOT_SCALE="$2"; shift 2 ;;
        --delay) export TESSERA_APP_SHOT_DELAY="$2"; shift 2 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done

BIN="$BUILD/bin/tessera-app-$APP"
[ -x "$BIN" ] || { echo "no $BIN - run scripts/build.sh first (and check apps/$APP/CMakeLists.txt)" >&2; exit 2; }
mkdir -p "$(dirname "$OUT")"
export TESSERA_APP_SHOT="$OUT"
export TESSERA_MOCK=1
# Hermetic: never pick up the developer's real shell.conf (dark mode, reduce motion).
XDG_CONFIG_HOME="$(mktemp -d)"; export XDG_CONFIG_HOME
trap 'rm -rf "${XDG_CONFIG_HOME:?}"' EXIT
export QML_IMPORT_PATH="$BUILD/qml"
export TESSERA_QML_DIR="$BUILD/qml"
export QT_QUICK_CONTROLS_STYLE=Basic
unset WAYLAND_DISPLAY

if [ "$GL" = 1 ]; then
    xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" \
        env QT_QPA_PLATFORM=xcb LIBGL_ALWAYS_SOFTWARE=1 "$BIN"
    exit 0
fi
env QT_QPA_PLATFORM=offscreen "$BIN"
