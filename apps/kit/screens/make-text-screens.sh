#!/usr/bin/env bash
# Screenshots of the kit text components (KitTextField, KitTextArea, selection, loupe, edit
# menu) from TextDemo.qml, rendered with tessera-shot (GL, scale 2) at the app-area size.
#
#   apps/kit/screens/make-text-screens.sh [build dir]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BUILD="${1:-$ROOT/build}"
OUT="$ROOT/apps/kit/screens"
DEMO="$OUT/TextDemo.qml"
shot() { "$BUILD/bin/tessera-shot" --component "$DEMO" --size 393x807 --backdrop none "$@"; }

shot --out "$OUT/kit-textfields.png"
shot --props '{"dark":true}' --out "$OUT/kit-textfields-dark.png"
shot --props '{"scene":"selection"}' --out "$OUT/kit-selection.png"
shot --props '{"scene":"editmenu"}' --out "$OUT/kit-editmenu.png"
shot --props '{"scene":"editmenu","dark":true}' --out "$OUT/kit-editmenu-dark.png"
# Long press on "tomatoes", then drag right along the line (the caret rides 30 pt above the finger).
shot --props '{"scene":"loupe"}' \
    --script '[{"press":[268,436]},{"wait":700},{"move":[285,466],"ms":200},{"move":[300,466],"ms":200},{"wait":300}]' \
    --out "$OUT/kit-loupe.png"
