#!/usr/bin/env bash
# Regenerates the Calculator screenshots in apps/calculator/screens (scale 2).
#   apps/calculator/shots.sh [name...]      default: all
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/apps/calculator/screens"
SHOT="$ROOT/apps/tools/app-shot.sh"

# key centres (pt): columns x 57 / 150 / 243 / 337, rows y 365 / 457 / 552 / 645 / 738
TYPED='[{"tap":[57,552]},{"tap":[150,552]},{"tap":[337,645]},{"tap":[57,645]},{"tap":[337,457]},{"tap":[150,645]},{"wait":500}]'
SELECTED='[{"tap":[243,457]},{"tap":[150,738]},{"tap":[337,457]},{"wait":500}]'
EXPR='[{"tap":[57,645]},{"tap":[150,645]},{"tap":[337,645]},{"tap":[243,645]},{"tap":[337,457]},{"tap":[57,552]},{"tap":[337,738]},{"wait":500}]'
SCI='[{"set":{"objectName":"calculator","property":"sciOpen","value":true}},{"wait":900},{"tap":[150,553]},{"tap":[57,553]},{"tap":[337,553]},{"wait":500}]'
MENU='[{"tap":[57,738]},{"wait":700}]'
CALLOUT='[{"tap":[57,552]},{"tap":[150,552]},{"longpress":[300,260],"ms":800},{"wait":400}]'
HISTORY='[{"tap":[57,645]},{"tap":[337,645]},{"tap":[150,645]},{"tap":[337,738]},{"tap":[22,34]},{"wait":900}]'

shot() { # name script [extra args]
    local name="$1" script="$2"
    shift 2
    if [ "${#WANT[@]}" -gt 0 ] && [[ ! " ${WANT[*]} " =~ " ${name} " ]]; then return; fi
    "$SHOT" calculator "$OUT/$name.png" --script "$script" "$@" 2>/dev/null
}
WANT=("$@")

shot main-light "$TYPED"
shot main-dark "$TYPED" --dark
shot operator-selected "$SELECTED"
shot expression-light "$EXPR"
shot expression-dark "$EXPR" --dark
shot scientific-light "$SCI"
shot scientific-dark "$SCI" --dark
shot menu-dark "$MENU" --dark
shot copy-callout "$CALLOUT"
shot history-dark "$HISTORY" --dark
