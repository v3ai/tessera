#!/usr/bin/env bash
# Measure what one key press costs the shell's GUI thread while typing into a real client.
#
#   modules/keyboard/tools/kb-typing.sh [--mode offscreen|weston] [--client CMD] [--text TEXT]
#
# Runs tessera nested (scripts/run-nested.sh; offscreen = software renderer, weston = GL on
# llvmpipe) with a client that focuses a text field (default tessera-keyboard-client).
# kb-type-probe.qml then types with real touches on the key caps and prints one "kb-type:"
# line per key and a summary (time inside the touch calls, GUI-thread stalls, frame gaps).
# Needs the QtVirtualKeyboard platform input context plugin (also looked for in
# $QT_PLUGIN_PATH).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
CLIENT="$BUILD/bin/tessera-keyboard-client"
MODE=offscreen
TEXT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --client) CLIENT="$2"; shift 2 ;;
        --mode) MODE="$2"; shift 2 ;;
        --text) TEXT="$2"; shift 2 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -x "$BUILD/bin/tessera" ] || { echo "build first: scripts/build.sh" >&2; exit 1; }

props=""
[ -n "$TEXT" ] && props="text: \"$TEXT\""
export TESSERA_EVAL="1000:var c = Qt.createComponent(\"file://$ROOT/modules/keyboard/tools/kb-type-probe.qml\");
var o = c.createObject(Registry.object(\"slot.keyboard\"), { $props });
if (!o) console.warn(c.errorString())"
export BUILD
export DELAY="${DELAY:-11000}"
"$ROOT/scripts/run-nested.sh" --mode "$MODE" --client "$CLIENT" "$BUILD/screens/kb-typing.png" 2>&1 \
    | grep -E "kb-type:|keyboard-client: text|tessera.keyboard|run-nested:" || true
