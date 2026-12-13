#!/usr/bin/env bash
# Fail if trademarked product names from the reference platform appear in code,
# QML, assets or build files (docs/*.md may mention them when describing
# reference behavior). Run by ctest as "legal.names".
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PATTERN='\biOS\b|iPhone|iPad|\bApple\b|SpringBoard|\bSiri\b|SF Pro|SF Symbols|San Francisco|Dynamic Island|AirDrop|AirPlay|FaceTime|iCloud|App Store|\bmacOS\b|watchOS|AirPods|Memoji|Animoji|Liquid Glass'
# Needs GNU grep (--exclude, \b). Exit status 1 is
# "no match"; anything else (a grep without these options prints its usage and fails) must not
# pass as clean.
if ! grep --version 2>/dev/null | grep -q GNU; then
    echo "legal.names: needs GNU grep" >&2
    exit 2
fi
# config: a Linux kernel configuration (packaging/kernel/*/config) carries the kernel's own menu titles.
rc=0
grep -rnE "$PATTERN" modules shell tools packaging scripts cmake site CMakeLists.txt \
    --exclude='*.md' --exclude='check-names.sh' --exclude='config' --exclude-dir=screens || rc=$?
case "$rc" in
    0) echo "legal.names: forbidden name found (see AGENTS.md, Legal)" >&2; exit 1 ;;
    1) echo "legal.names: clean" ;;
    *) echo "legal.names: grep failed ($rc)" >&2; exit 2 ;;
esac
