#!/usr/bin/env bash
# Regenerates the reference screenshots next to this script (needs a build).
#   apps/camera/screens/make-screens.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
EXTRA=("$@")

# Mock captures live in a temp dir; start from an empty library so the thumbnail is deterministic.
rm -rf /tmp/tessera-camera-mock

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" camera "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 | grep -v propagateSizeHints || true
}

SHUTTER='{"tap":[196,730]}'
VIDEO='{"tap":[280,658]},{"wait":700}'
SQUARE='{"tap":[364,658]},{"wait":700}'

shot photo-empty '{"wait":100}'
shot photo "$SHUTTER,{\"wait\":900}"
shot photo-dark "$SHUTTER,{\"wait\":900}" --dark
shot photo-options '{"tap":[44,30]},{"tap":[44,30]},{"tap":[196,30]},{"tap":[349,30]},{"wait":700}'
shot photo-zoom '{"tap":[216,549]},{"wait":900}'
shot photo-focus '{"tap":[130,250]},{"wait":250}'
shot photo-timer '{"tap":[196,30]},{"tap":[196,730]},{"wait":400}'
shot video-mode "$VIDEO"
shot video-recording "$VIDEO,{\"tap\":[196,730]},{\"wait\":2300}"
shot square-mode "$SQUARE"
shot mode-swipe '{"drag":{"from":[300,300],"to":[220,300],"ms":300,"release":false}},{"wait":150}'
shot flash-flip '{"tap":[349,730]},{"wait":120}'
