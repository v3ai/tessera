#!/usr/bin/env bash
# Create apps/<name>/ from apps/_template.
#
#   apps/tools/new-app.sh <name> "<Title>" [Categories]
#
#   <name>        lowercase letters/digits/dashes: notes, voice-memos (also the directory name)
#   <Title>       launcher label: "Notes"
#   [Categories]  freedesktop categories, default "Utility;"  (e.g. "Office;Utility;")
#
# Re-run cmake (scripts/build.sh does it: apps/*/CMakeLists.txt is globbed), then
#   build/bin/tessera-app-<name>, ctest -R app.<name>, apps/tools/app-shot.sh <name> out.png
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NAME="${1:-}"
TITLE="${2:-}"
CATEGORIES="${3:-Utility;}"
[[ "$NAME" =~ ^[a-z][a-z0-9-]*$ ]] || { sed -n '2,12p' "$0"; exit 2; }
[ -n "$TITLE" ] || { echo "give a title" >&2; exit 2; }
DEST="$ROOT/apps/$NAME"
[ ! -e "$DEST" ] || { echo "apps/$NAME already exists" >&2; exit 1; }
[ "$NAME" != "kit" ] || { echo "'kit' is reserved" >&2; exit 1; }

CAMEL=""
IFS='-' read -ra PARTS <<< "$NAME"
for p in "${PARTS[@]}"; do CAMEL+="$(tr '[:lower:]' '[:upper:]' <<< "${p:0:1}")${p:1}"; done
ID="org.tessera.$CAMEL"

cp -r "$ROOT/apps/_template" "$DEST"
mv "$DEST/tests/tst_template.qml" "$DEST/tests/tst_$NAME.qml"
mkdir -p "$DEST/screens"

# Only plain text files get edited.
while IFS= read -r -d '' f; do
    sed -i \
        -e "s/NAME template/NAME $NAME/" \
        -e "s/TITLE \"Template\"/TITLE \"$TITLE\"/" \
        -e "s/org\.tessera\.Template/$ID/g" \
        -e "s/TesseraApp\.Template/TesseraApp.$CAMEL/g" \
        -e "s/title: \"Template\"/title: \"$TITLE\"/" \
        -e "s/name: \"Template\"/name: \"$CAMEL\"/" \
        -e "s|CATEGORIES \"Utility;\"|CATEGORIES \"$CATEGORIES\"|" \
        -e "/^    NODISPLAY$/d" \
        -e "s/COMMENT \"Starting point for a new Tessera app\"/COMMENT \"$TITLE\"/" \
        -e "s/KEYWORDS template example/KEYWORDS ${NAME//-/ }/" \
        "$f"
done < <(find "$DEST" -type f \( -name '*.qml' -o -name CMakeLists.txt -o -name '*.md' \) -print0)

echo "created apps/$NAME ($ID)"
echo "next: draw assets/icon.svg, write your pages in apps/$NAME/qml, then scripts/build.sh && scripts/test.sh -L app.$NAME"
