#!/usr/bin/env bash
# Regenerates the player screenshots next to this script (needs a build). Mock collection, no audio.
#   apps/music/screens/make-screens.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" music "$HERE/$name.png" --script "[$script]" "$@" 2>&1 | grep -v propagateSizeHints || true
}
both() { # name script
    shot "$1" "$2"
    shot "$1-dark" "$2" --dark
}

# Library -> first Recently Added album -> Play: the mini player shows up.
PLAY='{"tap":[100,435]},{"wait":800},{"tap":[102,443]},{"wait":700}'
OPEN="$PLAY,{\"tap\":[150,703]},{\"wait\":900}"

both library '{"wait":100}'
both album '{"tap":[100,435]},{"wait":800}'
both mini "$PLAY"
both nowplaying "$OPEN"
shot nowplaying-paused "$OPEN,{\"tap\":[196,609]},{\"wait\":900}"
shot nowplaying-drag "$OPEN,{\"drag\":{\"from\":[196,300],\"to\":[196,520],\"ms\":500,\"release\":false}},{\"wait\":60}"
shot nowplaying-open-drag "$PLAY,{\"drag\":{\"from\":[196,703],\"to\":[196,430],\"ms\":500,\"release\":false}},{\"wait\":60}"
both queue "$OPEN,{\"tap\":[296,756]},{\"wait\":900}"
both lyrics-empty "$OPEN,{\"tap\":[96,756]},{\"wait\":900}"
shot library-pull '{"drag":{"from":[196,300],"to":[196,480],"ms":500,"release":false}},{"wait":60}'
