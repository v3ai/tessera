#!/usr/bin/env bash
# Regenerates the reference screenshots next to this script (needs a build).
#   apps/camera/screens/make-screens.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT="$HERE/../../tools/app-shot.sh"
EXTRA=("$@")

# Mock captures live in a private temp dir per run: every shot starts with an empty library and
# default settings.

shot() { # name script [options...]
    local name="$1" script="$2"; shift 2
    "$SHOT" camera "$HERE/$name.png" --script "[$script]" "$@" "${EXTRA[@]}" 2>&1 | grep -v propagateSizeHints || true
}

SHUTTER='{"tap":[196,730]}'
VIDEO='{"tap":[124,660]},{"wait":900}'
# Options strip: the chevron opens it; glyph centres at y 648 (photo: flash, aspect, timer, grid).
OPTS='{"tap":[196,30]},{"wait":500}'
CLOSE='{"tap":[196,30]},{"wait":700}'
ASPECT="$OPTS,{\"tap\":[150,648]},{\"wait\":900},$CLOSE"
REVIEW="$SHUTTER,{\"wait\":1200},{\"tap\":[56,730]},{\"wait\":900}"

shot photo-empty '{"wait":100}'
shot photo "$SHUTTER,{\"wait\":900}"
shot photo-dark "$SHUTTER,{\"wait\":900}" --dark
shot photo-options "{\"tap\":[44,30]},{\"tap\":[44,30]},$OPTS,{\"tap\":[242,648]},{\"tap\":[334,648]},{\"wait\":700}"
shot video-options "$VIDEO,$OPTS,{\"wait\":300}"
shot photo-zoom '{"tap":[216,549]},{"wait":900}'
shot photo-focus '{"tap":[130,250]},{"wait":250}'
shot photo-timer "$OPTS,{\"tap\":[242,648]},{\"tap\":[196,730]},{\"wait\":400}"
shot photo-square "$ASPECT"
shot photo-16x9 "$OPTS,{\"tap\":[150,648]},{\"wait\":300},{\"tap\":[150,648]},{\"wait\":900},$CLOSE"
shot video-mode "$VIDEO"
shot video-recording "$VIDEO,{\"tap\":[196,730]},{\"wait\":2300}"
shot mode-swipe '{"drag":{"from":[100,300],"to":[180,300],"ms":300,"release":false}},{"wait":150}'
shot flash-flip '{"tap":[349,730]},{"wait":120}'
shot review "$REVIEW"
shot review-dark "$REVIEW" --dark
shot review-drag "$REVIEW,{\"drag\":{\"from\":[196,360],\"to\":[230,560],\"ms\":500,\"release\":false}},{\"wait\":100}"
shot photo-hold-record '{"drag":{"from":[196,730],"to":[236,730],"ms":1400,"release":false}},{"wait":100}'
shot photo-hold-locked '{"drag":{"from":[196,730],"to":[338,730],"ms":1400,"release":true}},{"wait":1200}'
shot photo-exposure '{"tap":[130,250]},{"wait":300},{"drag":{"from":[250,420],"to":[250,364],"ms":500,"release":false}},{"wait":100}'
shot photo-locked '{"longpress":[200,300]},{"wait":900}'
shot photo-zoom-dial '{"drag":{"from":[196,549],"to":[46,549],"ms":600,"release":false}},{"wait":250}'
# The app's own GStreamer pipeline on a test pattern (needs GStreamer; GL to show the video frames).
TESSERA_CAMERA_REAL=1 TESSERA_CAMERA_PIPELINE=test shot pipeline-test '{"wait":2000}' --gl
# Every attempt of the pipeline fails (caps-less test source): the error, its detail and Retry.
TESSERA_CAMERA_REAL=1 TESSERA_CAMERA_PIPELINE=test-unnegotiated shot camera-error '{"wait":2500}'
