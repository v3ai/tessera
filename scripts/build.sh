#!/usr/bin/env bash
# Configure (once) and build everything into build/ with Ninja.
#
#   scripts/build.sh [extra cmake -D options...]
#
# Env: BUILD=dir (default build), BUILD_TYPE (default RelWithDebInfo),
#      TESSERA_WERROR=ON to turn warnings into errors (CI).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"

if [ ! -f "$BUILD/build.ninja" ] || [ $# -gt 0 ]; then
    cmake -S "$ROOT" -B "$BUILD" -G Ninja \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
        -DTESSERA_WERROR="${TESSERA_WERROR:-OFF}" \
        "$@"
fi
cmake --build "$BUILD" -j"$(nproc)"
