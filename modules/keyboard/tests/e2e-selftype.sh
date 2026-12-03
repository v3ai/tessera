#!/usr/bin/env bash
# keyboard.e2e_selftype - type into a real Wayland client through the on-screen keyboard.
#
#   e2e-selftype.sh <source dir> <build dir> [late|caret|slow|emoji|terminal|field]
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
#
# slow (keyboard.e2e_slowclient): the client stalls 300 ms on every text change. Typing five
# letters must not take the shell that long: Qt's compositor waits for the client after each
# input method event on qt_text_input_method_v1, so Qt clients get their text as key events.
#
# terminal (keyboard.e2e_terminal): tessera-keyboard-rawclient, a text-input-v3 client that
# behaves like a terminal emulator (no surrounding text, delete_surrounding_text ignored).
# "lsx", Backspace, " -la", Return must arrive as the line "ls -la": Backspace and Return as
# real keys. field (keyboard.e2e_field_v3): the same client as a text field that reports its
# text; typing, Backspace and Return edit it all the same.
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
client="$BUILD/bin/tessera-keyboard-client"
case "$VARIANT" in terminal|field) client="$BUILD/bin/tessera-keyboard-rawclient" ;; esac
[ -x "$client" ] || { echo "missing $client" >&2; exit 1; }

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
if [ "$VARIANT" = emoji ]; then
    # A letter, an emoji (a surrogate pair), a letter with an accent, a letter.
    TESSERA_KEYBOARD_SELFTYPE=$'a\U0001F600\u00e9b'
    expect=$'keyboard-client: text=a\U0001F600\u00e9b'
fi
if [ "$VARIANT" = slow ]; then
    client="$client --slow-text 300"
    # Before: 5 keys x 300 ms inside the typing call. The budget only has to tell that apart
    # from "does not wait at all" (a few ms; wall clock, so scaled for emulated runs).
    export TESSERA_KEYBOARD_SELFTYPE_MAX_MS=$((250 * scale))
    DELAY=$((DELAY + 3000))
    extra=(--expect-log "keyboard: self-typing took" --forbid-log "keyboard: self-typing blocked the shell")
fi
if [ "$VARIANT" = terminal ] || [ "$VARIANT" = field ]; then
    TESSERA_KEYBOARD_SELFTYPE=$'lsx\b -la\n'
    expect="rawclient: line=ls -la"
    extra=(--expect-log "rawclient: text=ls\$" --forbid-log "rawclient: delete_surrounding .* ignored")
    # The field also creates its text input late, like a GTK entry (the first
    # text-input-v3 client of a session used to get no keyboard then).
    [ "$VARIANT" = field ] && client="$client --surrounding --late"
fi
if [ "$VARIANT" = late ]; then
    export TESSERA_TEST_SLOT_DELAY="keyboard:$((3000 * scale))"
    DELAY=$((DELAY + 3000))
    extra=(--expect-log "keyboard: a field asked for the keyboard before it existed")
fi
exec "$ROOT/scripts/run-nested.sh" --mode offscreen \
    --client "$client" \
    --expect-log "$expect" \
    "${extra[@]}" \
    "$BUILD/screens/keyboard-e2e${VARIANT:+-$VARIANT}.png"
