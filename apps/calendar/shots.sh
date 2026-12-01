#!/usr/bin/env bash
# Regenerates apps/calendar/screens/*.png (light + dark of the main screens and a few states).
#   apps/calendar/shots.sh [name-filter]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$ROOT/apps/calendar/screens"
FILTER="${1:-}"
mkdir -p "$S"

shot() {   # name, script ("" for none), extra flags...
    local name="$1" script="$2"; shift 2
    [[ -z "$FILTER" || "$name" == *"$FILTER"* ]] || return 0
    local args=()
    [[ -n "$script" ]] && args=(--script "$script")
    timeout 120 "$ROOT/apps/tools/app-shot.sh" calendar "$S/$name.png" "${args[@]}" "$@" 2>&1 | grep -v propagate || true
}

for mode in light dark; do
    flag=(); [[ $mode == dark ]] && flag=(--dark)
    shot "month-$mode"     ""                                                       "${flag[@]}"
    shot "year-$mode"      '[{"tap":[50,22]},{"wait":1200}]'                        "${flag[@]}"
    shot "day-$mode"       '[{"tap":[84,346]},{"wait":1200}]'                       "${flag[@]}"
    shot "detail-$mode"    '[{"tap":[196,627]},{"wait":1000}]'                      "${flag[@]}"
    shot "editor-$mode"    '[{"tap":[367,22]},{"wait":1200}]'                       "${flag[@]}"
    shot "editor-wheels-$mode" '[{"tap":[367,22]},{"wait":1000},{"tap":[311,250]},{"wait":1100}]' "${flag[@]}"
    shot "editor-pills-$mode" '[{"tap":[367,22]},{"wait":1000},{"type":"Team lunch"},{"wait":300}]' "${flag[@]}"
    shot "editor-calendar-open-$mode" '[{"tap":[367,22]},{"wait":1000},{"tap":[190,250]},{"wait":1100}]' "${flag[@]}"
    shot "calendars-$mode" '[{"tap":[330,760]},{"wait":1200}]'                      "${flag[@]}"
done

# long-press menu needs real blur: GL renderer on a private Xvfb
shot "menu-light" '[{"longpress":[196,627],"ms":800},{"wait":1000}]' --gl
