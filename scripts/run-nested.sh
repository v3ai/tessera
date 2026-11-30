#!/usr/bin/env bash
# Prove that real Wayland clients composite inside tessera, with no display.
#
#   scripts/run-nested.sh [--mode weston|xvfb|offscreen] [--client CMD] [OUT.png]
#
# weston (default): `weston --backend=headless --renderer=gl` is the parent
#                   compositor; tessera runs inside it as a Wayland client
#                   (QT_QPA_PLATFORM=wayland) and serves its own socket.
# xvfb:             tessera runs on a private Xvfb (xcb + GLX/llvmpipe).
# offscreen:        tessera runs on the offscreen QPA (software renderer).
# In every mode tessera launches the client (default: tessera-testclient, a
# shm-buffer Qt window) on its own socket and writes a screenshot of its output.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
MODE=weston
CLIENT="$BUILD/bin/tessera-testclient"
OUT="$ROOT/docs/screens/nested-compositing.png"
DELAY="${DELAY:-3000}"

while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="$2"; shift 2 ;;
        --client) CLIENT="$2"; shift 2 ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) OUT="$1"; shift ;;
    esac
done

[ -x "$BUILD/bin/tessera" ] || { echo "build first: scripts/build.sh" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"

if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -w "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
    XDG_RUNTIME_DIR="$(mktemp -d)"
    export XDG_RUNTIME_DIR
fi

export TESSERA_MOCK=1
export TESSERA_FAKE_TIME="${TESSERA_FAKE_TIME:-2026-06-01T10:30:00}"
unset QT_SCALE_FACTOR
CHILD_SOCKET="tessera-nested-$$"
LOG="$(mktemp)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
    rm -f "$LOG"
}
trap cleanup EXIT

run_tessera() {
    "$BUILD/bin/tessera" --mock --unlocked --socket "$CHILD_SOCKET" \
        --exec "$CLIENT" \
        --screenshot "$OUT" --screenshot-delay "$DELAY" --quit-after-screenshot
}

case "$MODE" in
    weston)
        PARENT_SOCKET="tessera-weston-$$"
        weston --backend=headless --renderer=gl --socket="$PARENT_SOCKET" \
               --width=1080 --height=2340 --idle-time=0 >"$LOG" 2>&1 &
        PIDS+=($!)
        for _ in $(seq 100); do
            [ -S "$XDG_RUNTIME_DIR/$PARENT_SOCKET" ] && break
            sleep 0.1
        done
        [ -S "$XDG_RUNTIME_DIR/$PARENT_SOCKET" ] || { echo "weston did not start:" >&2; cat "$LOG" >&2; exit 1; }
        WAYLAND_DISPLAY="$PARENT_SOCKET" QT_QPA_PLATFORM=wayland LIBGL_ALWAYS_SOFTWARE=1 run_tessera
        ;;
    xvfb)
        unset WAYLAND_DISPLAY
        xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" \
            env QT_QPA_PLATFORM=xcb "$BUILD/bin/tessera" --mock --unlocked --socket "$CHILD_SOCKET" \
            --exec "$CLIENT" --screenshot "$OUT" --screenshot-delay "$DELAY" --quit-after-screenshot
        ;;
    offscreen)
        unset WAYLAND_DISPLAY
        QT_QPA_PLATFORM=offscreen run_tessera
        ;;
    *) echo "unknown mode $MODE" >&2; exit 2 ;;
esac

echo "screenshot: $OUT"
