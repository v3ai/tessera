#!/usr/bin/env bash
# Run the whole test suite headless (offscreen QPA, mock backends, fake clock).
#
#   scripts/test.sh                 # everything
#   scripts/test.sh -L homescreen   # one module (ctest labels = module names)
#   scripts/test.sh -R tst_core     # by name
#
# Extra arguments go straight to ctest. Every test fails on any QML warning.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
[ -f "$BUILD/CTestTestfile.cmake" ] || { echo "no build in $BUILD - run scripts/build.sh first" >&2; exit 1; }

# Never talk to the developer's real session from tests.
unset WAYLAND_DISPLAY
export QT_QPA_PLATFORM=offscreen
if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -w "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
    # One stable private dir per user (not a new mktemp dir per run).
    XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/tessera-runtime-$(id -u)"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    export XDG_RUNTIME_DIR
fi

exec ctest --test-dir "$BUILD" --output-on-failure -j"$(nproc)" "$@"
