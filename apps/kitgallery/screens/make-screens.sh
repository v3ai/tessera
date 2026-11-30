#!/usr/bin/env bash
# Regenerates the reference screenshots next to this script (needs a build).
#   apps/kitgallery/screens/make-screens.sh [--gl]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
EXTRA=("$@")

go() { printf '{"call":{"objectName":"gallery","method":"go","args":["%s"]}},{"wait":900}' "$1"; }
shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 | grep -v propagateSizeHints || true
}

shot home '{"wait":100}'
shot home-dark '{"wait":100}' --dark
shot navigation "$(go navigation)"
# Drag the list up 70pt: the large title has collapsed into the inline title.
shot navigation-collapsed "$(go navigation),{\"drag\":{\"from\":[200,600],\"to\":[200,520],\"ms\":300,\"release\":false}},{\"wait\":300}"
# Mid back-swipe: finger at x=200, the page below peeks out with parallax.
shot navigation-backswipe "$(go navigation),{\"tap\":[200,200]},{\"wait\":900},{\"drag\":{\"from\":[6,400],\"to\":[160,400],\"ms\":300,\"release\":false}},{\"wait\":100}"
shot lists "$(go lists)"
shot lists-swipe "$(go lists),{\"drag\":{\"from\":[300,615],\"to\":[190,615],\"ms\":300,\"release\":true}},{\"wait\":700}"
shot controls "$(go controls)"
shot controls-dark "$(go controls)" --dark
shot presentation "$(go presentation)"
shot sheet "$(go presentation),{\"tap\":[200,162]},{\"wait\":1000}"
shot action-sheet "$(go presentation),{\"tap\":[200,206]},{\"wait\":1000}"
shot alert "$(go presentation),{\"tap\":[200,250]},{\"wait\":1000}"
shot context-menu "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}" --gl
shot content "$(go content)"
shot content-dark "$(go content)" --dark
shot tabs "$(go tabs)"
shot motion "$(go motion),{\"tap\":[320,250]},{\"wait\":120}"
echo "screens written to $HERE"
