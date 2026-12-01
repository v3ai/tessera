#!/usr/bin/env bash
# Regenerates the screenshots next to this script (needs a build). Mock library, scale 2.
#   apps/photos/screens/make-screens.sh [name...]     (no names: all of them)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
ONLY=" $* "

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    if [ "$ONLY" != "  " ] && [[ "$ONLY" != *" $name "* ]]; then return 0; fi
    "$SHOT" photos "$HERE/$name.png" --script "[$script]" "$@" 2>&1 | grep -v -e propagateSizeHints -e wrote || true
}

ALBUMS='{"tap":[294,780]},{"wait":800}'
SCROLLED="$ALBUMS,{\"drag\":{\"from\":[196,600],\"to\":[196,260],\"ms\":400}},{\"wait\":1200}"
# Viewer on a recent photo, Edit, Exposure +20 with the ruler.
VIEW='{"wait":400},{"tap":[118,560]},{"wait":900}'
EDIT="$VIEW,{\"tap\":[367,21]},{\"wait\":900},{\"tap\":[254,650]},{\"wait\":600},{\"drag\":{\"from\":[196,710],\"to\":[148,710],\"ms\":600}},{\"wait\":900}"

shot library '{"wait":400}'
shot library-dark '{"wait":400}' --dark
shot library-3col '{"wait":400},{"call":{"objectName":"allGrid","method":"zoomToColumns","args":[3]}},{"wait":1000},{"expect":{"objectName":"allGrid","property":"columns","value":3}}'
shot library-13col '{"wait":400},{"call":{"objectName":"allGrid","method":"zoomToColumns","args":[13]}},{"wait":1000},{"expect":{"objectName":"allGrid","property":"columns","value":13}}'
shot albums "$ALBUMS"
shot albums-dark "$SCROLLED" --dark
shot albums-scrolled "$SCROLLED"
shot editor "$VIEW,{\"tap\":[367,21]},{\"wait\":900},{\"tap\":[292,768]},{\"wait\":900}"
shot editor-adjust "$EDIT"
shot editor-adjust-dark "$EDIT" --dark
shot recently-deleted "$SCROLLED,{\"tap\":[196,680]},{\"wait\":1000}"
shot select-drag '{"wait":400},{"tap":[358,21]},{"wait":600},{"drag":{"from":[39,312],"to":[196,390],"ms":600,"release":false}},{"wait":150}'
