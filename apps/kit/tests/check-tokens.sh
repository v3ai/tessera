#!/usr/bin/env bash
# ctest kit.token_sync: the lines between "@shared-tokens begin <file>" and "@shared-tokens end"
# in apps/kit/qml/*.qml must exist verbatim (ignoring indentation) in <file> of the repo, so the
# Kit tokens cannot drift from Tessera.Core's Theme/Motion without a red test.
#
#   check-tokens.sh <repo root>
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
status=0
checked=0

for kit in "$ROOT"/apps/kit/qml/*.qml; do
    grep -q '@shared-tokens begin' "$kit" || continue
    ref_rel="$(sed -n 's|.*@shared-tokens begin \([^ ]*\).*|\1|p' "$kit" | head -n 1)"
    ref="$ROOT/$ref_rel"
    [ -f "$ref" ] || { echo "FAIL: $kit refers to missing $ref_rel" >&2; status=1; continue; }
    ref_trimmed="$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' "$ref")"
    while IFS= read -r line; do
        t="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
        case "$t" in ''|//*) continue ;; esac
        checked=$((checked + 1))
        if ! printf '%s\n' "$ref_trimmed" | grep -Fxq -- "$t"; then
            echo "FAIL: $(basename "$kit") drifted from $ref_rel: $t" >&2
            status=1
        fi
    done < <(awk '/@shared-tokens begin/{on=1; next} /@shared-tokens end/{on=0} on' "$kit")
done

[ "$checked" -gt 40 ] || { echo "FAIL: only $checked shared token lines found (markers missing?)" >&2; status=1; }
[ "$status" -eq 0 ] && echo "kit tokens in sync ($checked lines)"
exit "$status"
