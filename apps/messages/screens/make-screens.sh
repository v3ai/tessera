#!/usr/bin/env bash
# Regenerates the reference screenshots next to this script (needs a build).
#   apps/messages/screens/make-screens.sh [--gl]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
EXTRA=("$@")

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" messages "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 | grep -v propagateSizeHints || true
}

MAYA='{"tap":[76,200]},{"wait":900}'                 # pinned cell
SEARCH='{"tap":[196,121]},{"wait":300}'
COMPOSE='{"tap":[366,22]},{"wait":900}'
FAILED='{"call":{"objectName":"listPage","method":"openUri","args":["sms:+15550000?body=Are%20you%20still%20at%20the%20station%3F"]}},{"wait":900},{"call":{"objectName":"inputBar","method":"submit","args":[]}},{"wait":1600}'

shot list '{"wait":100}'
shot list-dark '{"wait":100}' --dark
shot thread "$MAYA"
shot thread-dark "$MAYA" --dark
shot thread-typing "$MAYA,{\"tap\":[196,770]},{\"type\":\"Sounds good, see you there\"},{\"wait\":500}"
shot thread-times "$MAYA,{\"drag\":{\"from\":[320,420],\"to\":[200,422],\"ms\":300,\"release\":false}},{\"wait\":200}"
shot thread-failed "$FAILED"
shot thread-menu "$MAYA,{\"longpress\":[150,560],\"ms\":800},{\"wait\":700}"
shot details "$MAYA,{\"tap\":[196,60]},{\"wait\":900}"
shot details-dark "$MAYA,{\"tap\":[196,60]},{\"wait\":900}" --dark
shot search "$SEARCH,{\"type\":\"rope\"},{\"wait\":500}"
shot search-dark "$SEARCH,{\"type\":\"rope\"},{\"wait\":500}" --dark
shot swipe-leading '{"drag":{"from":[30,383],"to":[120,383],"ms":300}},{"wait":700}'
shot swipe '{"drag":{"from":[370,307],"to":[200,307],"ms":300}},{"wait":700}'
shot context-menu '{"longpress":[200,307],"ms":800},{"wait":800}'
shot compose "$COMPOSE,{\"type\":\"we\"},{\"wait\":500}"
shot compose-dark "$COMPOSE,{\"type\":\"we\"},{\"wait\":500}" --dark
shot compose-thread "$COMPOSE,{\"type\":\"weber\"},{\"key\":\"Return\"},{\"wait\":800}"
