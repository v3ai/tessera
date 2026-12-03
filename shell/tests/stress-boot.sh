#!/usr/bin/env bash
# Start the nested shell many times at once and fail if any run crashes.
#
#   shell/tests/stress-boot.sh [-n RUNS] [-j PARALLEL]
#
# Regression test for the intermittent boot crash (SIGSEGV in QQmlConnections::
# connectSignalsToMethods while the deferred slots were incubated, ~2 s after start): it
# showed in about 1 run in 7 with 16 shells at a time on a 32 thread host, never with one.
# Runs the offscreen nested mode of run-nested.sh with the test environment. Exit 0 if every
# shell survived, 1 on any non-zero exit (the log of the first failure is printed), 77
# (ctest SKIP) under emulation (TESSERA_TEST_TIMEOUT_SCALE > 1).
# QV4_GC_TIMELIMIT=5 in the environment brings the crash back (default is off, see
# shell/src/incubationcontroller.h).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
RUNS=24
PAR=12
while getopts n:j: o; do
    case "$o" in
        n) RUNS="$OPTARG" ;;
        j) PAR="$OPTARG" ;;
        *) exit 2 ;;
    esac
done
case "${TESSERA_TEST_TIMEOUT_SCALE:-1}" in ''|1) ;; *) echo "skipped under emulation"; exit 77 ;; esac

TMP="$(mktemp -d)"
trap 'rm -rf -- "${TMP:?}"' EXIT
export BUILD DELAY="${DELAY:-3500}"
: "${QT_QPA_PLATFORM:=offscreen}"

one() {
    if ! "$ROOT/scripts/run-nested.sh" --mode offscreen "$TMP/shot-$1.png" >"$TMP/log-$1" 2>&1; then
        echo "$1" >>"$TMP/failed"
    fi
    rm -f "$TMP/shot-$1.png"
}

for ((b = 0; b < RUNS; b += PAR)); do
    for ((j = 0; j < PAR && b + j < RUNS; j++)); do
        one $((b + j)) &
    done
    wait
done

if [ -s "$TMP/failed" ]; then
    n=$(wc -l <"$TMP/failed")
    first=$(head -n 1 "$TMP/failed")
    echo "stress-boot: $n of $RUNS shells failed; log of run $first:" >&2
    tail -n 40 "$TMP/log-$first" >&2
    exit 1
fi
echo "stress-boot: $RUNS shells, $PAR at a time, none crashed"
