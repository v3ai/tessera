#!/usr/bin/env bash
# Frame-cost and startup measurements of a Tessera app (or the Kit perf scene), headless.
#
#   apps/tools/app-perf.sh <app|kit> [--runs N] [--sw] [--list NAME] [--script JSON|@file] [--startup-only]
#
#   <app>            directory name under apps/ (contacts, photos, ...) or "kit" for
#                    apps/kit/perf/ListPerf.qml (2000-row list, push/pop, sheet, tabs)
#   --runs N         repeat N times and print the median of every number (default 3)
#   --sw             software renderer on the offscreen platform (default: GL on a private Xvfb
#                    with llvmpipe, which exercises the same scene graph paths as the phone GPU)
#   --list NAME      objectName of the list to fling (default: the app's main list, if known)
#   --script ...     scenario steps (default: the built-in scenario of the app, see below)
#   --startup-only   only time startup (exec -> first frame), N runs
#
# Uses the runner's TESSERA_APP_PERF mode (apps/kit/runner/apprunner.cpp): the render loop is
# "basic" (polish, sync and GL calls on the GUI thread) and {"perf":"begin"} ...
# {"perf":"end","label":"x"} sections report the GUI thread's CPU time per frame: frameMeanMs /
# P95 / Max, framesOver4ms (the phone is ~4x slower per core, so > 4 ms here is ~ a dropped 60 Hz
# frame there), wakeupsPerS, cpuPct, rssKb. llvmpipe rasterizes on its own threads, so
# rasterMs (process CPU minus GUI thread) is a rough proxy for the GPU fill cost.
# Mock data sizes: TESSERA_MOCK_SCALE=N multiplies the mock data of contacts, notes, music and
# photos (e.g. contacts 46 -> ~2000 rows, notes 56 -> ~500, music 20 -> ~1000 songs).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
APP="${1:-}"
[ -n "$APP" ] || { sed -n '2,22p' "$0"; exit 2; }
shift

RUNS=3
GL=1
SCRIPT=""
STARTUP=0
LIST=""
while [ $# -gt 0 ]; do
    case "$1" in
        --runs) RUNS="$2"; shift 2 ;;
        --sw) GL=0; shift ;;
        --script) SCRIPT="$2"; shift 2 ;;
        --list) LIST="$2"; shift 2 ;;
        --startup-only) STARTUP=1; shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done

BIN="$BUILD/bin/tessera-app-$APP"
if [ "$APP" = kit ]; then
    BIN="$BUILD/bin/tessera-app-kitgallery"
    export TESSERA_APP_SHOT_QML="$ROOT/apps/kit/perf/ListPerf.qml"
fi
[ -x "$BIN" ] || { echo "no $BIN - run scripts/build.sh first" >&2; exit 2; }

# Built-in scenarios: idle, finger scroll (large title collapse), flings, push / pop.
begin='{"perf":"begin"}'
end() { printf '{"perf":"end","label":"%s"}' "$1"; }
drag_up='{"drag":{"from":[196,700],"to":[196,200],"ms":400}}'
drag_down='{"drag":{"from":[196,200],"to":[196,700],"ms":400}}'
fling() { printf '{"flick":{"objectName":"%s","vx":0,"vy":%s}},{"wait":1600}' "$1" "$2"; }
idle="$begin,{\"wait\":2000},$(end idle)"
scroll() { # objectName of the flickable
    printf '%s' "$begin,$drag_up,{\"wait\":300},$(end finger-scroll),$begin,$(fling "$1" -5000),$(fling "$1" -5000),$(fling "$1" -5000),$(end fling-down),$begin,$(fling "$1" 6000),$(fling "$1" 6000),$(end fling-up)"
}
if [ -z "$SCRIPT" ]; then
    case "$APP" in
        kit)
            SCRIPT="[$idle,$(scroll perfList),$begin,{\"call\":{\"objectName\":\"perfListPage\",\"method\":\"openDetail\"}},{\"wait\":900},$(end push),$begin,{\"call\":{\"objectName\":\"perfStack\",\"method\":\"pop\"}},{\"wait\":900},$(end pop),$begin,{\"call\":{\"objectName\":\"perfListPage\",\"method\":\"openSheet\"}},{\"wait\":900},$(end sheet-present),$begin,{\"call\":{\"objectName\":\"perfSheet\",\"method\":\"dismiss\"}},{\"wait\":900},$(end sheet-dismiss),$begin,{\"call\":{\"objectName\":\"perfTabs\",\"method\":\"select\",\"args\":[1]}},{\"wait\":600},$(end tab-first-open),$begin,{\"call\":{\"objectName\":\"perfTabs\",\"method\":\"select\",\"args\":[0]}},{\"wait\":600},$(end tab-switch-back)]"
            ;;
        *)
            if [ -z "$LIST" ]; then
                case "$APP" in
                    contacts) LIST=contactList ;;
                    messages) LIST=conversationList ;;
                    notes) LIST=noteList
                        SETUP='{"call":{"objectName":"foldersPage","method":"openFolder","args":["all"]}},{"wait":1200},' ;;
                    music) LIST=songsList
                        SETUP='{"call":{"objectName":"libraryPage","method":"go","args":["SongsPage.qml",{}]}},{"wait":1200},' ;;
                esac
            fi
            if [ -n "$LIST" ]; then
                SCRIPT="[${SETUP:-}$idle,$(scroll "$LIST")]"
            else
                SCRIPT="[$idle,$begin,$drag_up,{\"wait\":300},$(end finger-scroll),$begin,$drag_down,{\"wait\":300},$(end finger-scroll-back)]"
            fi
            ;;
    esac
fi
[ "$STARTUP" = 1 ] && SCRIPT="[]"

export TESSERA_APP_PERF=1
export TESSERA_MOCK=1
export QML_IMPORT_PATH="$BUILD/qml"
export TESSERA_QML_DIR="$BUILD/qml"
export QT_QUICK_CONTROLS_STYLE=Basic
export TESSERA_APP_SHOT_DELAY="${TESSERA_APP_SHOT_DELAY:-900}"
XDG_CONFIG_HOME="$(mktemp -d)"; export XDG_CONFIG_HOME
OUTDIR="$(mktemp -d)"
trap 'rm -rf "${XDG_CONFIG_HOME:?}" "${OUTDIR:?}"' EXIT
export TESSERA_APP_SHOT="$OUTDIR/perf.png"
export TESSERA_APP_SHOT_SCRIPT="$SCRIPT"
[ "$STARTUP" = 1 ] && export TESSERA_APP_PERF_EXIT=1
unset WAYLAND_DISPLAY

run_once() {
    if [ "$GL" = 1 ]; then
        xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" \
            env QT_QPA_PLATFORM=xcb LIBGL_ALWAYS_SOFTWARE=1 LP_NUM_THREADS=${LP_NUM_THREADS:-1} "$BIN" 2>&1
    else
        env QT_QPA_PLATFORM=offscreen "$BIN" 2>&1
    fi
}

for i in $(seq "$RUNS"); do
    run_once | sed -n 's/^tessera-perf: //p' > "$OUTDIR/run$i.jsonl" || true
done

python3 -I - "$OUTDIR" "$RUNS" <<'EOF'
import json, sys, statistics, collections
out, runs = sys.argv[1], int(sys.argv[2])
rows = collections.OrderedDict()
for i in range(1, runs + 1):
    try:
        lines = open(f"{out}/run{i}.jsonl").read().splitlines()
    except OSError:
        continue
    for l in lines:
        o = json.loads(l)
        rows.setdefault(o["label"], []).append(o)
if not rows:
    print("no perf output (did the app start?)", file=sys.stderr)
    sys.exit(3)
for label, objs in rows.items():
    keys = [k for k in objs[0] if k != "label"]
    for o in objs:
        if "busyMs" in o and "processCpuMs" in o:
            o["rasterMs"] = max(0.0, o["processCpuMs"] - o["busyMs"])
    keys = [k for k in objs[0] if k != "label"]
    med = {k: statistics.median([o.get(k, 0) for o in objs]) for k in keys}
    print(json.dumps({"label": label, "runs": len(objs), **{k: round(v, 2) for k, v in med.items()}}))
EOF
