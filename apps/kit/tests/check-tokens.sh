#!/usr/bin/env bash
# ctest kit.token_sync: the lines between "@shared-tokens begin <file>" and "@shared-tokens end"
# in apps/kit/qml/*.qml must exist verbatim (ignoring indentation) in <file> of the repo, in the
# SAME enclosing QtObject (so radius.small cannot be satisfied by spacing.small or a stray line),
# and every property that <file> declares in a group listed in COMPLETE_GROUPS (the Kit copies
# those whole: spacing) must be in the Kit block too, so added tokens are noticed. Other groups
# (radius) legitimately hold shell-only entries.
#
#   check-tokens.sh <repo root>
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
status=0
checked=0
COMPLETE_GROUPS=".spacing"

# Prints "<QtObject path>|<trimmed line>" for every non-empty, non-comment line of stdin.
qualify() {
    awk '
        { t = $0; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t) }
        t == "" || t ~ /^\/\// { next }
        {
            path = ""
            for (i = 1; i <= n; ++i) path = path "." name[i]
            print path "|" t
            o = gsub(/\{/, "{", t); c = gsub(/\}/, "}", t)
            if (t ~ /^readonly property QtObject [A-Za-z_]+: QtObject \{/) {
                nm = t; sub(/^readonly property QtObject /, "", nm); sub(/:.*/, "", nm)
                n++; name[n] = nm; at[n] = depth
            }
            depth += o - c
            while (n > 0 && depth <= at[n]) n--
        }'
}

for kit in "$ROOT"/apps/kit/qml/*.qml; do
    grep -q '@shared-tokens begin' "$kit" || continue
    ref_rel="$(sed -n 's|.*@shared-tokens begin \([^ ]*\).*|\1|p' "$kit" | head -n 1)"
    ref="$ROOT/$ref_rel"
    [ -f "$ref" ] || { echo "FAIL: $kit refers to missing $ref_rel" >&2; status=1; continue; }
    ref_q="$(qualify < "$ref")"
    kit_q="$(awk '/@shared-tokens begin/{on=1; next} /@shared-tokens end/{on=0} on' "$kit" | qualify)"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        checked=$((checked + 1))
        # here-string, not a pipe: with `set -o pipefail`, grep -q exiting at the first match makes printf die
        # with SIGPIPE on a long reference and the pipeline reports a false "drift" (a flaky ctest)
        if ! grep -Fxq -- "$line" <<< "$ref_q"; then
            echo "FAIL: $(basename "$kit") drifted from $ref_rel: ${line#*|} (in '${line%%|*}')" >&2
            status=1
        fi
    done <<< "$kit_q"
    # Groups copied by the Kit block must be complete.
    groups="$(printf '%s\n' "$kit_q" | sed -n 's/^\(\.[A-Za-z_.]*\)|.*/\1/p' | sort -u)"
    groups="$(for g in $groups; do case " $COMPLETE_GROUPS " in *" $g "*) echo "$g" ;; esac; done)"
    while IFS= read -r g; do
        [ -n "$g" ] || continue
        while IFS= read -r line; do
            case "${line#*|}" in
                "readonly property "*|"property "*)
                    if ! grep -Fxq -- "$line" <<< "$kit_q"; then
                        echo "FAIL: $ref_rel has a token in '$g' that $(basename "$kit") lacks: ${line#*|}" >&2
                        status=1
                    fi ;;
            esac
        done < <(printf '%s\n' "$ref_q" | grep -F -- "$g|" || true)
    done <<< "$groups"
done

# The Kit leads core on the foundations spec (type ramp, colour set, radii live outside the block
# until core adopts them, docs/core-requests/kit-foundation.md), so the block is small but must not vanish.
if [ "$checked" -le 15 ]; then
    echo "FAIL: only $checked shared token lines found (markers missing?)" >&2
    status=1
fi
if [ "$status" -eq 0 ]; then
    echo "kit tokens in sync ($checked lines)"
fi
exit "$status"
