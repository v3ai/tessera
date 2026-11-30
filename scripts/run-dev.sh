#!/usr/bin/env bash
# Run tessera in a window on your desktop (nested in your Wayland session, or on X11).
#
#   scripts/run-dev.sh [tessera options...]     e.g. --exec foot --show-touches
#
# Mock backends, unlocked, FP4 profile. Dev keys: F1 power, F2 vol-, F3 vol+,
# F4/Super home. Launch clients into it with:
#   WAYLAND_DISPLAY=<socket printed at start> QT_QPA_PLATFORM=wayland <app>
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
[ -x "$BUILD/bin/tessera" ] || "$ROOT/scripts/build.sh"

if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"
elif [ -n "${DISPLAY:-}" ]; then
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-xcb}"
else
    echo "no WAYLAND_DISPLAY or DISPLAY; use scripts/run-nested.sh for headless runs" >&2
    exit 1
fi
export TESSERA_MOCK="${TESSERA_MOCK:-1}"
exec "$BUILD/bin/tessera" --unlocked "$@"
