#!/usr/bin/env bash
# Screenshots of the Kit foundations (type ramp, text sizes, colour set, elevation, shapes, reduce
# motion) taken in the gallery app. Needs a build.
#   apps/kit/screens/make-screens.sh
# Text size / accessibility options come from TESSERA_KIT_SETTINGS (same shape as settings.json).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"

go() { printf '{"call":{"objectName":"gallery","method":"go","args":["%s"]}},{"wait":900}' "$1"; }
shot() { # name settings-json script [options...]
    local name="$1" settings="$2" script="$3"; shift 3
    TESSERA_KIT_SETTINGS="$settings" "$SHOT" kitgallery "$HERE/$name.png" --script "[$script]" "$@" 2>&1 \
        | grep -v propagateSizeHints || true
}
LARGE='{"display":{"textSize":6},"accessibility":{"boldText":true}}'
AX='{"display":{"textSize":9},"accessibility":{"largerText":true}}'
IC='{"accessibility":{"increaseContrast":true}}'
RT='{"accessibility":{"reduceTransparency":true}}'

shot lists '{}' "$(go lists)"
shot lists-dark '{}' "$(go lists)" --dark
shot lists-ic-dark "$IC" "$(go lists)" --dark
shot lists-ax "$AX" "$(go lists)"
shot controls '{}' "$(go controls)"
shot controls-dark '{}' "$(go controls)" --dark
shot alert '{}' "$(go presentation),{\"call\":{\"objectName\":\"alert\",\"method\":\"present\"}},{\"wait\":1000}"
shot alert-largetext "$LARGE" "$(go presentation),{\"call\":{\"objectName\":\"alert\",\"method\":\"present\"}},{\"wait\":1000}"
shot action-sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"actionSheet\",\"method\":\"present\"}},{\"wait\":1000}" --dark
shot sheet-dark '{}' "$(go presentation),{\"call\":{\"objectName\":\"sheet\",\"method\":\"present\",\"args\":[\"large\"]}},{\"wait\":1000}" --dark
shot context-menu-rt "$RT" "$(go presentation),{\"longpress\":[120,300],\"ms\":700},{\"wait\":900}"
# Reduce motion: a push cross-fades (100 ms in: both pages in place, the new one half visible).
shot kit-rm-push-mid '{"reduceMotion":true}' "{\"call\":{\"objectName\":\"gallery\",\"method\":\"go\",\"args\":[\"lists\"]}},{\"wait\":120}"
echo "screens written to $HERE"
