#!/usr/bin/env bash
# Fail if trademarked product names from the reference platform appear in code,
# QML, assets or build files (docs/*.md may mention them when describing
# reference behavior). Run by ctest as "legal.names".
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PATTERN='\biOS\b|iPhone|iPad|\bApple\b|SpringBoard|\bSiri\b|SF Pro|SF Symbols|San Francisco|Dynamic Island|AirDrop|AirPlay|FaceTime|iCloud|App Store|\bmacOS\b|watchOS|AirPods|Memoji|Animoji|Liquid Glass'
if grep -rnE "$PATTERN" modules shell tools packaging scripts cmake CMakeLists.txt \
        --exclude='*.md' --exclude='check-names.sh' --exclude-dir=screens; then
    echo "legal.names: forbidden name found (see AGENTS.md, Legal)" >&2
    exit 1
fi
echo "legal.names: clean"
