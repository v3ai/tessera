#!/bin/sh
# shell.startup_budget: boots tessera (offscreen, mock, locked like the phone) and checks the
# "tessera: startup:" lines of shell/src/startuptrace.*:
#   - the first frame does not wait for the deferred slots (Main.qml "boot order"): the shell
#     is created, and a frame is on screen, before "all slots ready";
#   - every deferred slot arrives (the line exists);
#   - generous budgets, so only a regression by a large factor fails on a loaded host:
#     first frame within FIRST_FRAME_MS, all slots within ALL_SLOTS_MS (both times
#     TESSERA_TEST_TIMEOUT_SCALE).
# Usage: startup_budget.sh <tessera binary>
set -eu
TESSERA="$1"
SCALE="${TESSERA_TEST_TIMEOUT_SCALE:-1}"
case "$SCALE" in ''|*[!0-9]*|0) SCALE=1 ;; esac
FIRST_FRAME_MS=$(( ${FIRST_FRAME_MS:-5000} * SCALE ))
ALL_SLOTS_MS=$(( ${ALL_SLOTS_MS:-12000} * SCALE ))
if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -w "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
    XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/tessera-runtime-$(id -u)"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    export XDG_RUNTIME_DIR
fi
# Plain mktemp only: BusyBox (the pmOS package build's check()) has no --suffix.
TMPD="$(mktemp -d)"
LOG="$TMPD/startup.log"
SHOT="$TMPD/startup.png"
trap 'rm -rf -- "$TMPD"' EXIT
# Mock boots unlocked: the home screen is in the first frame, the lock screen is deferred
# (tests/tst_bootorder.qml covers the locked boot).
QT_QPA_PLATFORM=offscreen "$TESSERA" --mock --socket "tessera-startup-$$" \
    --screenshot "$SHOT" --screenshot-delay $(( ALL_SLOTS_MS + 1000 )) --quit-after-screenshot >"$LOG" 2>&1 &
pid=$!
# Quit as soon as everything reported (the screenshot is only the safety net).
i=0
while kill -0 "$pid" 2>/dev/null; do
    if grep -q 'tessera: startup: all slots ready' "$LOG"; then
        kill "$pid" 2>/dev/null || true
        break
    fi
    i=$((i + 1))
    [ "$i" -gt $(( (ALL_SLOTS_MS + 3000) / 100 )) ] && break
    sleep 0.1
done
wait "$pid" 2>/dev/null || true
cat "$LOG"
line1="$(grep -o 'startup: shell created at [0-9]* ms, first frame at [0-9]* ms' "$LOG" | head -n 1)"
line2="$(grep -o 'startup: all slots ready at [0-9]* ms' "$LOG" | head -n 1)"
[ -n "$line1" ] || { echo "startup_budget: no first frame reported" >&2; exit 1; }
[ -n "$line2" ] || { echo "startup_budget: the deferred slots never all loaded" >&2; exit 1; }
created="$(echo "$line1" | sed 's/.*created at \([0-9]*\) ms.*/\1/')"
frame="$(echo "$line1" | sed 's/.*first frame at \([0-9]*\) ms/\1/')"
slots="$(echo "$line2" | sed 's/.*ready at \([0-9]*\) ms/\1/')"
echo "startup_budget: created $created ms, first frame $frame ms, all slots $slots ms" \
     "(budgets $FIRST_FRAME_MS / $ALL_SLOTS_MS)"
[ "$slots" -gt "$created" ] || {
    echo "startup_budget: all slots were ready when the shell was created: nothing deferred past the first frame" >&2
    exit 1
}
[ "$frame" -le "$FIRST_FRAME_MS" ] || { echo "startup_budget: first frame over budget" >&2; exit 1; }
[ "$slots" -le "$ALL_SLOTS_MS" ] || { echo "startup_budget: deferred slots over budget" >&2; exit 1; }
echo "startup_budget: ok"
