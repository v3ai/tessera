#!/usr/bin/env bash
# Regenerates the reference screenshots next to this script (needs a build).
#   apps/contacts/screens/make-screens.sh [--gl]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
EXTRA=("$@")

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" contacts "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 | grep -v propagateSizeHints || true
}
# A shot in light and dark.
both() { shot "$1" "$2"; shot "$1-dark" "$2" --dark; }

open() { echo "{\"call\":{\"objectName\":\"listPage\",\"method\":\"openUri\",\"args\":[\"$1\"]}},{\"wait\":900}"; }
ADA="$(open x-tessera-contact:mock-ada)"
EDIT="$(open 'x-tessera-contact:mock-ada?edit=1')"

both list '{"wait":100}'
both detail "$ADA"
both detail-bottom "$ADA,{\"scroll\":{\"at\":[196,500],\"dy\":-500}},{\"wait\":700}"
shot detail-chooser "$(open x-tessera-contact:mock-maya),{\"tap\":[150,278]},{\"wait\":700}"
both edit "$EDIT"
shot edit-delete-reveal "$EDIT,{\"set\":{\"objectName\":\"phoneField0\",\"property\":\"deleting\",\"value\":true}},{\"wait\":600}"
shot edit-discard "$EDIT,{\"set\":{\"objectName\":\"cardEdit\",\"property\":\"company\",\"value\":\"Brandt Cycles Ltd\"}},{\"call\":{\"objectName\":\"cardEdit\",\"method\":\"requestCancel\",\"args\":[]}},{\"wait\":700}"
both new '{"tap":[371,22]},{"wait":900}'
shot new-from-link "$(open 'x-tessera-contact:new?tel=%2B15550177&name=Parcel%20Desk')"
shot pick-contact "$(open 'x-tessera-contact:add?tel=%2B15550177')"
both search '{"tap":[196,121]},{"wait":300},{"type":"berg"},{"wait":400}'
shot search-empty '{"tap":[196,121]},{"wait":300},{"type":"zzq"},{"wait":400}'
both scrub '{"drag":{"from":[386,250],"to":[386,401],"ms":400,"release":false}},{"wait":250}'
shot sticky '{"call":{"objectName":"listPage","method":"jumpTo","args":["M"]}},{"wait":200},{"scroll":{"at":[196,500],"dy":-30}},{"wait":600}'
both swipe '{"drag":{"from":[340,325],"to":[250,325],"ms":300}},{"wait":700}'
both context '{"longpress":[150,325],"ms":800},{"wait":800}'
both menu '{"tap":[22,22]},{"wait":700}'
both import '{"call":{"objectName":"importSheet","method":"openSheet","args":[]}},{"wait":900}'
both export-alert '{"tap":[22,22]},{"wait":700},{"tap":[200,685]},{"wait":800}'
both no-handler '{"call":{"objectName":"noHandlerAlert","method":"present","args":[]}},{"wait":800}'
