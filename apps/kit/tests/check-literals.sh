#!/usr/bin/env bash
# ctest kit.no_literal_radius: Kit components take corner radii and type from tokens
# (foundations spec 6.3, 3.9). Fails on
#   radius: <number>            (also topLeftRadius: ... and friends; 0 is allowed)
#   font.pixelSize: <number>    font.weight: Font.<X>  (use text styles / KitTheme.weight())
# in apps/kit/qml. Capsules and circles (`radius: height / 2`) are expressions and pass.
#
#   check-literals.sh <repo root>
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
status=0
while IFS= read -r hit; do
    echo "FAIL: literal radius: $hit" >&2
    status=1
done < <(grep -nE '^[[:space:]]*[A-Za-z]*[Rr]adius:[[:space:]]*[0-9.]+[[:space:]]*(//.*)?$' "$ROOT"/apps/kit/qml/*.qml \
             | grep -vE ':[[:space:]]*[A-Za-z]*[Rr]adius:[[:space:]]*0[[:space:]]*(//.*)?$' || true)
while IFS= read -r hit; do
    echo "FAIL: literal font size/weight: $hit" >&2
    status=1
done < <(grep -nE 'font\.pixelSize:[[:space:]]*[0-9.]+[[:space:]]*$|font\.weight:[[:space:]]*Font\.' "$ROOT"/apps/kit/qml/*.qml || true)
if [ "$status" -eq 0 ]; then
    echo "kit: no literal radii or font sizes"
fi
exit "$status"
