#!/usr/bin/env bash
# Measure (and look at) the keyboard presentation with a real Wayland client.
#
#   modules/keyboard/tools/kb-timing.sh [--dark] [--shots MS,MS,...] [--out DIR] [-- CLIENT ARGS]
#
# Runs tessera nested on a private Xvfb (GL: the keyboard's Material really blurs) with
# tessera-keyboard-client, which focuses its field 1.5 s after it is active and drops the
# focus 1.5 s later (client arguments after "--" replace those, e.g.
# "-- --focus-after 1500 --unfocus-after 1500 --cycles 3 --slow-resize 250").
# kb-probe.qml prints one "kb-probe:" line per frame of each slide and a summary; with
# --shots it writes DIR/<light|dark>-<show|hide>-<ms>.png that many ms after each show and
# hide starts (default DIR build/kb-timing). Needs xvfb-run and the QtVirtualKeyboard
# platform input context plugin (also looked for in $QT_PLUGIN_PATH).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
OUT="$BUILD/kb-timing"
MODE=light
SHOTS=""
CLIENT_ARGS=(--focus-after 1500 --unfocus-after 1500)
while [ $# -gt 0 ]; do
    case "$1" in
        --dark) MODE=dark; shift ;;
        --shots) SHOTS="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --) shift; CLIENT_ARGS=("$@"); break ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) echo "unknown argument $1" >&2; exit 2 ;;
    esac
done
command -v xvfb-run >/dev/null || { echo "xvfb-run is not installed" >&2; exit 1; }
[ -x "$BUILD/bin/tessera" ] && [ -x "$BUILD/bin/tessera-keyboard-client" ] || { echo "build first: scripts/build.sh" >&2; exit 1; }
mkdir -p "$OUT"

export TESSERA_MOCK=1
export TESSERA_FAKE_TIME="${TESSERA_FAKE_TIME:-2026-06-01T10:30:00}"
if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -w "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
    XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/tessera-runtime-$(id -u)"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    export XDG_RUNTIME_DIR
fi
unset WAYLAND_DISPLAY

props=""
[ -n "$SHOTS" ] && props="shotPrefix: \"$OUT/$MODE-\", shotTimes: [$SHOTS]"
dark=""
[ "$MODE" = dark ] && dark="ShellState.darkMode = true;"
probe="var c = Qt.createComponent(\"file://$ROOT/modules/keyboard/tools/kb-probe.qml\");
var o = c.createObject(Registry.object(\"slot.keyboard\"), { $props });
if (!o) console.warn(c.errorString())"

# Long enough for the client's focus / unfocus cycles after a ~1 s start.
cycles=1
for ((i = 0; i < ${#CLIENT_ARGS[@]}; ++i)); do
    [ "${CLIENT_ARGS[$i]}" = --cycles ] && cycles="${CLIENT_ARGS[$((i + 1))]}"
done
delay=$((3000 + 3500 * cycles))

xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" \
    env QT_QPA_PLATFORM=xcb "$BUILD/bin/tessera" --mock --unlocked --socket "kb-timing-$$" \
    --exec "$BUILD/bin/tessera-keyboard-client ${CLIENT_ARGS[*]}" \
    --eval "1000:$dark $probe" \
    --screenshot "$OUT/$MODE-final.png" --screenshot-delay "$delay" --quit-after-screenshot 2>&1 \
    | grep -E "kb-probe:|keyboard-client: (focus|unfocus|drawn)|tessera: startup" || true
