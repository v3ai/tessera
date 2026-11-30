#!/usr/bin/env bash
# Proof that an app runs inside the nested compositor, launched the way the shell launches it.
#
#   apps/tools/run-nested-app.sh <app> [OUT.png] [--mode offscreen|weston|xvfb] [--scale S]
#
# The shell's AppModel reads the build tree's .desktop files (build/share/applications, via
# TESSERA_APPLICATIONS_DIRS), the Exec line of <app> is started in tessera's own Wayland
# session (scripts/run-nested.sh), and the run fails unless tessera logs a window with the
# app's desktop id as app_id. The screenshot is the whole shell output (status bar + app).
# TESSERA_APP_SOFTWARE=1 gives the client the software renderer, which the offscreen
# compositor needs (no EGL there); on weston/xvfb you can unset it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
APP="${1:-}"
[ -n "$APP" ] || { sed -n '2,13p' "$0"; exit 2; }
shift
OUT="$BUILD/screens/nested-app-$APP.png"
MODE=offscreen
EXTRA=()
while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="$2"; shift 2 ;;
        --scale) EXTRA+=(--scale "$2"); shift 2 ;;
        *) OUT="$1"; shift ;;
    esac
done

DESKTOP_DIR="$BUILD/share/applications"
BIN="$BUILD/bin/tessera-app-$APP"
[ -x "$BIN" ] || { echo "no $BIN - run scripts/build.sh first" >&2; exit 2; }
DESKTOP_FILE="$(grep -l "^Exec=$BIN\$" "$DESKTOP_DIR"/*.desktop | head -n 1)"
[ -n "$DESKTOP_FILE" ] || { echo "no .desktop for $APP in $DESKTOP_DIR" >&2; exit 2; }
APP_ID="$(basename "$DESKTOP_FILE" .desktop)"
EXEC="$(sed -n 's/^Exec=//p' "$DESKTOP_FILE" | head -n 1)"

export TESSERA_APPLICATIONS_DIRS="$DESKTOP_DIR"
export TESSERA_QML_DIR="$BUILD/qml"
export TESSERA_APP_SOFTWARE="${TESSERA_APP_SOFTWARE:-1}"
exec "$ROOT/scripts/run-nested.sh" --mode "$MODE" --client "$EXEC" \
    --expect-log "window [0-9]+ added app_id=$APP_ID( |\$)" "${EXTRA[@]}" "$OUT"
