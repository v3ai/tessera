#!/usr/bin/env bash
# Regenerates the Notes screenshots in apps/notes/screens (mock data, scale 2).
#   apps/notes/shots.sh [name...]      default: all
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/apps/notes/screens"
SHOT="$ROOT/apps/tools/app-shot.sh"

ALL='[{"tap":[200,125]},{"wait":900}]'
TRIP='[{"tap":[200,125]},{"wait":900},{"tap":[200,250]},{"wait":900}]'
MIXED='[{"tap":[200,125]},{"wait":900},{"tap":[200,320]},{"wait":900}]'
EDITING='[{"tap":[200,125]},{"wait":900},{"tap":[200,250]},{"wait":900},{"tap":[250,185]},{"wait":300},{"tap":[100,155]},{"wait":400}]'
SELECT='[{"tap":[200,125]},{"wait":900},{"tap":[200,250]},{"wait":900},{"tap":[250,185]},{"wait":300},{"tap":[230,155]},{"wait":400},{"call":{"objectName":"editorText","method":"selectWord"}},{"wait":400}]'

shot() { # name script [extra args]
    local name="$1" script="$2"
    shift 2
    if [ "${#WANT[@]}" -gt 0 ] && [[ ! " ${WANT[*]} " =~ " ${name} " ]]; then return; fi
    "$SHOT" notes "$OUT/$name.png" --script "$script" "$@" 2>/dev/null
}
WANT=("$@")

shot folders '[]'
shot folders-dark '[]' --dark
shot list "$ALL"
shot list-dark "$ALL" --dark
shot editor "$MIXED"
shot editor-dark "$MIXED" --dark
shot editor-checklist "$TRIP"
shot editor-checklist-dark "$TRIP" --dark
shot editor-editing "$EDITING"
shot notes-selection "$SELECT"
