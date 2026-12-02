#!/usr/bin/env bash
# keyboard.e2e_selftype - type into a real Wayland client through the on-screen keyboard.
#
#   e2e-selftype.sh <source dir> <build dir>
#
# tessera runs nested (offscreen) and launches tessera-keyboard-client, a Qt Quick window
# with a focused TextInput. When the client's field asks for the input panel, Keyboard.qml
# types $TESSERA_KEYBOARD_SELFTYPE through KeyboardEngine -> InputContext -> text-input,
# and the client prints "keyboard-client: text=<value>". Exit 77 (ctest SKIP) when the
# QtVirtualKeyboard platform input context plugin is not installed.
set -euo pipefail

ROOT="$1"
BUILD="$2"
plugins="$(qtpaths6 --query QT_INSTALL_PLUGINS 2>/dev/null || qmake6 -query QT_INSTALL_PLUGINS 2>/dev/null || true)"
if ! compgen -G "${plugins:-/nonexistent}/platforminputcontexts/*virtualkeyboard*" >/dev/null; then
    echo "SKIP: platforminputcontexts/libqtvirtualkeyboardplugin.so is not installed (qt6-virtualkeyboard-plugin)"
    exit 77
fi
[ -x "$BUILD/bin/tessera-keyboard-client" ] || { echo "missing $BUILD/bin/tessera-keyboard-client" >&2; exit 1; }

export TESSERA_KEYBOARD_SELFTYPE="hello"
# The client maps, asks for the panel and types after the shell's first frame; under
# QEMU the shell alone needs ~8 s to start, so the default 3 s (x scale) was too short.
export DELAY="${DELAY:-6000}"
export BUILD
exec "$ROOT/scripts/run-nested.sh" --mode offscreen \
    --client "$BUILD/bin/tessera-keyboard-client" \
    --expect-log "keyboard-client: text=hello" \
    "$BUILD/screens/keyboard-e2e.png"
