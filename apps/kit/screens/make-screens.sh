#!/usr/bin/env bash
# Screenshots of the Kit controls, menus and overlays (needs a build).
#   apps/kit/screens/make-screens.sh [name...]     (no name: all of them)
# Components that already have a gallery page are shot through the gallery app; the others
# through tests/shots/Shots.qml (tessera-kit-shots harness: one scene per name).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SHOT="$ROOT/apps/tools/app-shot.sh"
ONLY=("$@")

want() {
    [ ${#ONLY[@]} -eq 0 ] && return 0
    for n in "${ONLY[@]}"; do [ "$n" = "$1" ] && return 0; done
    return 1
}
go() { printf '{"call":{"objectName":"gallery","method":"go","args":["%s"]}},{"wait":900}' "$1"; }
gallery() { # name script [options...]
    local name="$1" script="$2"; shift 2
    want "$name" || return 0
    "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" 2>&1 | grep -v propagateSizeHints || true
}

LONG='[{"text":"Delete Every Photo Forever","destructive":true},{"text":"Keep Them All","bold":true}]'
MANY='['
for i in $(seq 1 13); do MANY="$MANY{\"text\":\"Choice $i\"}"; [ "$i" -lt 13 ] && MANY="$MANY,"; done
MANY="$MANY]"

gallery controls "$(go controls)"
gallery controls-dark "$(go controls)" --dark
# Knob held mid-drag: the lens.
gallery toggle-pressed "$(go controls),{\"drag\":{\"from\":[345,162],\"to\":[336,162],\"ms\":200,\"release\":false}},{\"wait\":300}"
gallery slider-pressed "$(go controls),{\"drag\":{\"from\":[148,250],\"to\":[200,250],\"ms\":300,\"release\":false}},{\"wait\":300}"
gallery alert "$(go presentation),{\"tap\":[200,250]},{\"wait\":1000}"
gallery alert-dark "$(go presentation),{\"tap\":[200,250]},{\"wait\":1000}" --dark
gallery alert-stacked "$(go presentation),{\"set\":{\"objectName\":\"alert\",\"property\":\"actions\",\"value\":$LONG}},{\"tap\":[200,250]},{\"wait\":1000},{\"expect\":{\"objectName\":\"alertAction1\",\"property\":\"width\",\"min\":200}}"
gallery action-sheet "$(go presentation),{\"tap\":[200,206]},{\"wait\":1000}"
gallery action-sheet-many "$(go presentation),{\"set\":{\"objectName\":\"actionSheet\",\"property\":\"actions\",\"value\":$MANY}},{\"tap\":[200,206]},{\"wait\":1000}"
gallery sheet "$(go presentation),{\"tap\":[200,162]},{\"wait\":1000}"
gallery sheet-large "$(go presentation),{\"tap\":[200,162]},{\"wait\":1000},{\"call\":{\"objectName\":\"sheet\",\"method\":\"setDetent\",\"args\":[\"large\"]}},{\"wait\":1000}"
gallery context-menu-soft "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}"
gallery context-menu "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}" --gl
echo "screens written to $HERE"

# Components without a gallery page: scenes in shots/tst_shots.qml (software renderer, scale 2).
if [ ${#ONLY[@]} -eq 0 ] || printf '%s\n' "${ONLY[@]}" | grep -q '^pickers\|^context-menu-preview\|^menu\|^slider-ticks\|^progress\|^buttons\|^shots$'; then
    funcs=()
    for n in "${ONLY[@]}"; do
        printf '%s\n' "$n" | grep -q '^pickers\|^context-menu-preview\|^menu\|^slider-ticks\|^progress\|^buttons' \
            && funcs+=("KitShots::test_${n//-/_}")
    done
    QT_QPA_PLATFORM=offscreen TESSERA_MOCK=1 QT_QUICK_CONTROLS_STYLE=Basic \
        XDG_CONFIG_HOME="${BUILD:-$ROOT/build}/test-config" \
        "${BUILD:-$ROOT/build}/bin/tessera-qmltest" -input "$HERE/shots/tst_shots.qml" \
        -import "${BUILD:-$ROOT/build}/qml" "${funcs[@]}" 2>&1 | grep -E "saved|FAIL" || true
fi
