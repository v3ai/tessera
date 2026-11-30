#!/usr/bin/env bash
# Configure (once) and build everything into build/ with Ninja.
#
#   scripts/build.sh [extra cmake -D options...]
#
# Env: BUILD=dir (default build), BUILD_TYPE (default RelWithDebInfo),
#      TESSERA_WERROR=ON to turn warnings into errors (CI),
#      TESSERA_CCACHE=0 to not use ccache even when it is installed.
#
# With ccache installed, every worktree shares one compiler cache: paths are
# made relative to the worktree root, so identical sources in different
# worktrees hit the same cache entries.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"

launcher=()
if [ "${TESSERA_CCACHE:-1}" != 0 ] && command -v ccache >/dev/null 2>&1; then
    export CCACHE_BASEDIR="$ROOT"
    export CCACHE_NOHASHDIR=1
    launcher=(-DCMAKE_CXX_COMPILER_LAUNCHER=ccache -DCMAKE_C_COMPILER_LAUNCHER=ccache)
fi

if [ ! -f "$BUILD/build.ninja" ] || [ $# -gt 0 ]; then
    cmake -S "$ROOT" -B "$BUILD" -G Ninja \
        "${launcher[@]}" \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
        -DTESSERA_WERROR="${TESSERA_WERROR:-OFF}" \
        "$@"
fi
cmake --build "$BUILD" -j"$(nproc)"
