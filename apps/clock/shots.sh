#!/usr/bin/env bash
# Regenerates Clock screenshots in apps/clock/screens (scale 2).
#   apps/clock/shots.sh [name...]      default: all listed here
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/apps/clock/screens"
SHOT="$ROOT/apps/tools/app-shot.sh"

# tab centres (pt): World Clock 49, Alarms 147, Stopwatch 245, Timers 344; y 778
WORLD='[{"wait":600}]'
ALARMS='[{"tap":[147,778]},{"wait":800}]'
TIMERS='[{"tap":[344,778]},{"wait":800}]'

shot() { # name script [extra args]
    local name="$1" script="$2"
    shift 2
    if [ "${#WANT[@]}" -gt 0 ] && [[ ! " ${WANT[*]} " =~ " ${name} " ]]; then return; fi
    "$SHOT" clock "$OUT/$name.png" --script "$script" "$@" 2>/dev/null
}
WANT=("$@")

shot world-light "$WORLD"
shot world-dark "$WORLD" --dark
shot alarms-light "$ALARMS"
shot alarms-dark "$ALARMS" --dark
shot timers-light "$TIMERS"
shot timers-dark "$TIMERS" --dark
