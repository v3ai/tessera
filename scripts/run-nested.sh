#!/usr/bin/env bash
# Prove that real Wayland clients composite inside tessera, with no display.
#
#   scripts/run-nested.sh [--mode weston|xvfb|offscreen] [--client CMD]
#                         [--scale S] [--expect-size WxH] [OUT.png]
#
# weston (default): `weston --backend=headless --renderer=gl` is the parent
#                   compositor; tessera runs inside it as a Wayland client
#                   (QT_QPA_PLATFORM=wayland) and serves its own socket.
# xvfb:             tessera runs on a private Xvfb (xcb + GLX/llvmpipe).
# offscreen:        tessera runs on the offscreen QPA (software renderer).
# In every mode tessera launches the client (default: tessera-testclient, a
# shm-buffer Qt window) on its own socket and writes a screenshot of its output
# (default build/screens/nested-compositing.png, never a tracked file).
# --scale S         run tessera at QT_SCALE_FACTOR=S (2.75 = the FP4 density).
# --expect-size WxH fail unless the test client settles at that configured size.
# --expect-log RE   fail unless some output line matches the extended regex RE
#                   (repeatable).
# --forbid-log RE   fail if any output line matches the extended regex RE
#                   (repeatable).
# --expect-final-focus RE
#                   fail unless the last "tessera: focus window ..." line matches RE.
# TESSERA_TEST_TIMEOUT_SCALE=N multiplies the screenshot delay (default 1).
# Exit status is non-zero if tessera fails, the client never maps, the
# screenshot is missing, or the expected size was not seen.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
MODE=weston
CLIENT="$BUILD/bin/tessera-testclient"
OUT="$BUILD/screens/nested-compositing.png"
DELAY="${DELAY:-3000}"
# Slow hosts (QEMU user-mode emulation in package builds): multiply the delay.
TIMEOUT_SCALE="${TESSERA_TEST_TIMEOUT_SCALE:-1}"
case "$TIMEOUT_SCALE" in ''|*[!0-9]*|0) TIMEOUT_SCALE=1 ;; esac
DELAY=$((DELAY * TIMEOUT_SCALE))
SCALE=""
EXPECT_SIZE=""
EXPECT_LOGS=()
FORBID_LOGS=()
EXPECT_FOCUS=""

while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="$2"; shift 2 ;;
        --client) CLIENT="$2"; shift 2 ;;
        --scale) SCALE="$2"; shift 2 ;;
        --expect-size) EXPECT_SIZE="$2"; shift 2 ;;
        --expect-log) EXPECT_LOGS+=("$2"); shift 2 ;;
        --forbid-log) FORBID_LOGS+=("$2"); shift 2 ;;
        --expect-final-focus) EXPECT_FOCUS="$2"; shift 2 ;;
        -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
        *) OUT="$1"; shift ;;
    esac
done

[ -x "$BUILD/bin/tessera" ] || { echo "build first: scripts/build.sh" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"
rm -f -- "${OUT:?}"

if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -w "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
    # One stable private dir per user (not a new mktemp dir per run).
    XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/tessera-runtime-$(id -u)"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    export XDG_RUNTIME_DIR
fi

export TESSERA_MOCK=1
export TESSERA_FAKE_TIME="${TESSERA_FAKE_TIME:-2026-06-01T10:30:00}"
unset QT_SCALE_FACTOR QT_SCALE_FACTOR_ROUNDING_POLICY
if [ -n "$SCALE" ]; then
    # Only tessera sees these; AppModel strips them from client environments.
    export QT_SCALE_FACTOR="$SCALE" QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough
fi
CHILD_SOCKET="tessera-nested-$$"
WESTON_LOG="$(mktemp)"
LOG="$(mktemp)"
PIDS=()
cleanup() {
    for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null || true; done
    rm -f -- "${WESTON_LOG:?}" "${LOG:?}"
}
trap cleanup EXIT

run_tessera() {
    "$BUILD/bin/tessera" --mock --unlocked --socket "$CHILD_SOCKET" \
        --exec "$CLIENT" \
        --screenshot "$OUT" --screenshot-delay "$DELAY" --quit-after-screenshot 2>&1 | tee "$LOG"
    return "${PIPESTATUS[0]}"
}

rc=0
case "$MODE" in
    weston)
        PARENT_SOCKET="tessera-weston-$$"
        weston --backend=headless --renderer=gl --socket="$PARENT_SOCKET" \
               --width=1080 --height=2340 --idle-time=0 >"$WESTON_LOG" 2>&1 &
        PIDS+=($!)
        for _ in $(seq 100); do
            [ -S "$XDG_RUNTIME_DIR/$PARENT_SOCKET" ] && break
            sleep 0.1
        done
        [ -S "$XDG_RUNTIME_DIR/$PARENT_SOCKET" ] || { echo "weston did not start:" >&2; cat "$WESTON_LOG" >&2; exit 1; }
        WAYLAND_DISPLAY="$PARENT_SOCKET" QT_QPA_PLATFORM=wayland LIBGL_ALWAYS_SOFTWARE=1 run_tessera || rc=$?
        ;;
    xvfb)
        unset WAYLAND_DISPLAY
        xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" \
            env QT_QPA_PLATFORM=xcb "$BUILD/bin/tessera" --mock --unlocked --socket "$CHILD_SOCKET" \
            --exec "$CLIENT" --screenshot "$OUT" --screenshot-delay "$DELAY" --quit-after-screenshot \
            2>&1 | tee "$LOG" || rc=$?
        ;;
    offscreen)
        unset WAYLAND_DISPLAY
        QT_QPA_PLATFORM=offscreen run_tessera || rc=$?
        ;;
    *) echo "unknown mode $MODE" >&2; exit 2 ;;
esac

[ "$rc" -eq 0 ] || { echo "run-nested: tessera exited with status $rc" >&2; exit 1; }
grep -qE 'window [0-9]+ added app_id=' "$LOG" || { echo "run-nested: the client never mapped a window" >&2; exit 1; }
[ -s "$OUT" ] || { echo "run-nested: no screenshot at $OUT" >&2; exit 1; }
if [ -n "$EXPECT_SIZE" ]; then
    # The client's last reported size is the one it settled on.
    last="$(grep -o 'testclient: size [0-9]*x[0-9]*' "$LOG" | tail -n 1 | sed 's/.*size //')"
    [ "$last" = "$EXPECT_SIZE" ] || {
        echo "run-nested: client settled at '${last:-none}', expected $EXPECT_SIZE" >&2
        exit 1
    }
fi
for re in "${EXPECT_LOGS[@]:-}"; do
    [ -z "$re" ] && continue
    grep -qE -- "$re" "$LOG" || { echo "run-nested: no output line matches: $re" >&2; exit 1; }
done
for re in "${FORBID_LOGS[@]:-}"; do
    [ -z "$re" ] && continue
    ! grep -qE -- "$re" "$LOG" || { echo "run-nested: forbidden output line matches: $re" >&2; exit 1; }
done
if [ -n "$EXPECT_FOCUS" ]; then
    last="$(grep 'tessera: focus window' "$LOG" | tail -n 1)"
    echo "$last" | grep -qE -- "$EXPECT_FOCUS" || {
        echo "run-nested: final focus line '${last:-none}' does not match: $EXPECT_FOCUS" >&2
        exit 1
    }
fi
echo "screenshot: $OUT"
