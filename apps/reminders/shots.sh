#!/usr/bin/env bash
# Regenerates Reminders screenshots in apps/reminders/screens (scale 2).
#   apps/reminders/shots.sh [name...]      default: all listed here
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/apps/reminders/screens"
SHOT="$ROOT/apps/tools/app-shot.sh"

OPEN_LIST='{"tap":[200,513]},{"wait":900}'
QUICK_ADD="[$OPEN_LIST,{\"tap\":[200,760]},{\"type\":\"Buy milk\"},{\"key\":\"Return\"},{\"type\":\"Coff\"},{\"wait\":900}]"
INLINE="[$OPEN_LIST,{\"tap\":[300,153]},{\"wait\":600}]"
# second row's circle, caught while the dot grows and the row waits before leaving
COMPLETE_MID="[$OPEN_LIST,{\"tap\":[43,218]},{\"wait\":350}]"

shot() { # name script [extra args]
    local name="$1" script="$2"
    shift 2
    if [ "${#WANT[@]}" -gt 0 ] && [[ ! " ${WANT[*]} " =~ " ${name} " ]]; then return; fi
    "$SHOT" reminders "$OUT/$name.png" --script "$script" "$@" 2>/dev/null
}
WANT=("$@")

shot today '[{"tap":[100,198]},{"wait":900}]'
shot today-dark '[{"tap":[100,198]},{"wait":900}]' --dark
shot scheduled '[{"tap":[290,198]},{"wait":900}]'
shot all '[{"tap":[290,294]},{"wait":900}]'
shot list-home "[$OPEN_LIST]"
shot list-home-dark "[$OPEN_LIST]" --dark
shot complete-mid "$COMPLETE_MID"
shot quick-add "$QUICK_ADD"
shot quick-add-dark "$QUICK_ADD" --dark
shot inline-edit "$INLINE"
