#!/usr/bin/env bash
# Matrix run of tessera-renderlate-bench (render late off / on) under Xvfb with real GL.
#   shell/tests/renderlate-bench.sh [build-dir] [seconds]
# Prints one RESULT line per run. The host has no vsync: the bench simulates a 60 Hz display
# (see tests/renderlate_bench.cpp). A quiet host is recommended: wake-up jitter counts as misses.
set -u
BUILD="${1:-build}"
SECS="${2:-10}"
BENCH="$BUILD/bin/tessera-renderlate-bench"
run() {
    timeout 90 xvfb-run -a -s "-screen 0 800x800x24" env QT_QPA_PLATFORM=xcb "$BENCH" --seconds "$SECS" "$@" 2>&1 | grep '^RESULT'
}
for swap in blocking queued; do
  for load in "light --sync-ms 1 --render-ms 3" "heavy --sync-ms 2 --render-ms 7 --spike-ms 9 --spike-every 90"; do
    name=${load%% *}
    args=${load#* }
    for scenario in drag tap idle-tap; do
      for late in off 3; do
        # shellcheck disable=SC2086
        run --swap "$swap" --scenario "$scenario" --late "$late" $args
      done
    done
  done
done
