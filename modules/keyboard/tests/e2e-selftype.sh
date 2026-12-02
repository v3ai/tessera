#!/usr/bin/env bash
# keyboard.e2e_selftype - type into a real Wayland client through the on-screen keyboard.
#
#   e2e-selftype.sh <source dir> <build dir> [late]
#
# tessera runs nested (offscreen) and launches tessera-keyboard-client, a Qt Quick window
# with a focused TextInput. When the client's field asks for the input panel, Keyboard.qml
# types $TESSERA_KEYBOARD_SELFTYPE through KeyboardEngine -> InputContext -> text-input,
# and the client prints "keyboard-client: text=<value>". Exit 77 (ctest SKIP) when the
# QtVirtualKeyboard platform input context plugin is not installed (it is also looked for
# in $QT_PLUGIN_PATH).
#
# late (keyboard.e2e_late): the shell holds its keyboard slot back for 3 s (x scale,
# TESSERA_TEST_SLOT_DELAY), so the client focuses and asks for the keyboard before the
# keyboard exists, as on a slow boot; the keyboard must pick that request up when it loads.
set -euo pipefail

ROOT="$1"
BUILD="$2"
VARIANT="${3:-}"
plugins="$(qtpaths6 --query QT_INSTALL_PLUGINS 2>/dev/null || qmake6 -query QT_INSTALL_PLUGINS 2>/dev/null || true)"
found=""
IFS=: read -r -a dirs <<< "${QT_PLUGIN_PATH:-}:${plugins:-/nonexistent}"
for d in "${dirs[@]}"; do
    [ -n "$d" ] || continue
    if compgen -G "$d/platforminputcontexts/*virtualkeyboard*" >/dev/null; then
        found=1
        break
    fi
done
if [ -z "$found" ]; then
    echo "SKIP: platforminputcontexts/libqtvirtualkeyboardplugin.so is not installed (qt6-virtualkeyboard-plugin)"
    exit 77
fi
[ -x "$BUILD/bin/tessera-keyboard-client" ] || { echo "missing $BUILD/bin/tessera-keyboard-client" >&2; exit 1; }

scale="${TESSERA_TEST_TIMEOUT_SCALE:-1}"
case "$scale" in ''|*[!0-9]*|0) scale=1 ;; esac

export TESSERA_KEYBOARD_SELFTYPE="hello"
# The client maps, asks for the panel and types after the shell's first frame; under
# QEMU the shell alone needs ~8 s to start, so the default 3 s (x scale) was too short.
export DELAY="${DELAY:-6000}"
export BUILD
extra=()
expect="keyboard-client: text=hello"
if [ "$VARIANT" = caret ]; then
    # Left arrow keys (what the space-bar trackpad sends) into the typed word, then one more
    # letter: the client must end up with exactly "helXlo" (the platform plugin's own input
    # method used to turn the word under the caret into a preedit and re-commit it).
    export TESSERA_KEYBOARD_SELFTYPE_LEFT=2
    DELAY=$((DELAY + 3000))
    expect="keyboard-client: text=helXlo"
fi
if [ "$VARIANT" = late ]; then
    export TESSERA_TEST_SLOT_DELAY="keyboard:$((3000 * scale))"
    DELAY=$((DELAY + 3000))
    extra=(--expect-log "keyboard: a field asked for the keyboard before it existed")
fi
exec "$ROOT/scripts/run-nested.sh" --mode offscreen \
    --client "$BUILD/bin/tessera-keyboard-client" \
    --expect-log "$expect" \
    "${extra[@]}" \
    "$BUILD/screens/keyboard-e2e${VARIANT:+-$VARIANT}.png"
