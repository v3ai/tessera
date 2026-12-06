#!/usr/bin/env bash
# Regenerate modules/keyboard/screens/*.png (scale 2) with tessera-shot.
#
#   modules/keyboard/tools/shots.sh [build dir]
#
# Until the input-context plugin ships on every host (core-request K1) the keyboard is
# shown through its tool hook (`previewVisible`), in the component or in the whole shell
# (through Registry "slot.keyboard"). Coordinates are points on the 393 x 851 FP4 screen:
# with the predictive bar the panel starts at y 528 (851 - 323).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BUILD="${1:-$ROOT/build}"
SHOT="$BUILD/bin/tessera-shot"
OUT="$ROOT/modules/keyboard/screens"
KB="Tessera.Keyboard/Keyboard"
mkdir -p "$OUT"

# Key centres (letters layer, panel with bar).
Q_ROW=599; A_ROW=653; Z_ROW=707; SPACE_ROW=761
show='{"previewVisible":true}'

"$SHOT" --component "$KB" --props "$show" --out "$OUT/keyboard.png"
"$SHOT" --component "$KB" --props "$show" --dark --out "$OUT/keyboard-dark.png"
# Microphone tapped with no speech engine (component, mock): the "not available" hint.
"$SHOT" --component "$KB" --props "$show" --script '[{"tap":[351,810]},{"wait":300}]' --out "$OUT/keyboard-dictation.png"
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"tap\":[48,$SPACE_ROW]},{\"wait\":200}]" --out "$OUT/keyboard-numbers.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewLayer":"symbols"}' --out "$OUT/keyboard-symbols.png"
# Finger held on g: the preview balloon.
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"press\":[196,$A_ROW]},{\"wait\":120}]" --out "$OUT/keyboard-preview.png"
# Double tap shift (from the auto-capitalised state: off, then caps lock).
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"tap\":[24,$Z_ROW]},{\"tap\":[24,$Z_ROW]},{\"wait\":200}]" --out "$OUT/keyboard-capslock.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewHints":65536}' --out "$OUT/keyboard-numpad.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewHints":1048576}' --out "$OUT/keyboard-phonepad.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewHints":2097152}' --out "$OUT/keyboard-email.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewHints":4194304,"previewEnterKey":3}' --out "$OUT/keyboard-url.png"
"$SHOT" --component "$KB" --props '{"previewVisible":true,"previewEnterKey":5}' --out "$OUT/keyboard-search.png"
# Typing "teh": the bar offers "the" (highlighted, applied by space).
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"tap\":[177,$Q_ROW]},{\"wait\":60},{\"tap\":[98,$Q_ROW]},{\"wait\":60},{\"tap\":[236,$A_ROW]},{\"wait\":300}]" \
    --out "$OUT/keyboard-predictive.png"
# Long-press e, slide two cells right.
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"tap\":[98,$Q_ROW]},{\"wait\":100},{\"press\":[98,$Q_ROW]},{\"wait\":600},{\"move\":[172,$Q_ROW],\"ms\":200},{\"wait\":100}]" \
    --out "$OUT/keyboard-accents.png"
# Hold space: the trackpad.
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"press\":[196,$SPACE_ROW]},{\"wait\":700},{\"move\":[230,$SPACE_ROW],\"ms\":200},{\"wait\":400}]" \
    --out "$OUT/keyboard-trackpad.png"
# Emoji page.
"$SHOT" --component "$KB" --props "$show" \
    --script "[{\"tap\":[42,810]},{\"wait\":500}]" --out "$OUT/keyboard-emoji.png"
"$SHOT" --component "$KB" --props "$show" --dark \
    --script "[{\"tap\":[42,810]},{\"wait\":500}]" --out "$OUT/keyboard-emoji-dark.png"
# Whole shell: search open with the keyboard, then Control Center over it (keyboard slides away,
# keyboardVisible stays true).
"$SHOT" --state '{"searchOpen":true}' \
    --script '[{"js":"Registry.object(\"slot.keyboard\").previewVisible = true"},{"wait":700},{"expect":{"keyboardVisible":true}}]' \
    --out "$OUT/keyboard-shell.png"
# Whole shell (mock speech engine, Registry "VoiceEngine"): microphone tapped, listening.
"$SHOT" --state '{"searchOpen":true}' \
    --script '[{"js":"Registry.object(\"slot.keyboard\").previewVisible = true"},{"wait":700},{"tap":[351,810]},{"wait":400}]' \
    --out "$OUT/keyboard-dictation-listening.png"
"$SHOT" --state '{"searchOpen":true}' \
    --script '[{"js":"Registry.object(\"slot.keyboard\").previewVisible = true"},{"wait":700},{"state":{"ccOpen":true}},{"wait":700},{"expect":{"keyboardVisible":true}}]' \
    --out "$OUT/keyboard-under-cc.png"
# Over an app (mock Notes): the app is shortened by the keyboard and its view reaches down under
# the panel (core AppSurfaceView inset), so the slide and the rounded corners show the app,
# never the black backdrop of the app layer. Mid-slide (90 ms in) and settled, light and dark.
"$SHOT" --windows notes \
    --script "[{\"js\":\"Registry.object(\\\"slot.keyboard\\\").previewVisible = true\"},{\"wait\":90},{\"shot\":\"$OUT/keyboard-over-app-slide.png\"},{\"wait\":900}]" \
    --out "$OUT/keyboard-over-app.png"
"$SHOT" --windows notes --dark \
    --script '[{"js":"Registry.object(\"slot.keyboard\").previewVisible = true"},{"wait":900}]' \
    --out "$OUT/keyboard-over-app-dark.png"
