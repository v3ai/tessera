#!/usr/bin/env bash
# Every module may write only the ShellState properties listed on the
# "Writes:" line of its README (AGENTS.md: "Write only the ShellState
# properties your README lists"). Run by ctest as "legal.shellstate_writes".
#
# Detected writes in modules/<m>/qml/*.qml and *.js:
#   ShellState.foo = ...            (assignment)
#   Binding { target: ShellState; property: "foo" ... }   (within 3 lines)
# Always allowed: closing an overlay (ShellState.<x>Open = false) and the
# methods dismissOverlays()/goHome()/lock(). Core and the shell are exempt.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Writable ShellState properties (MEMBER properties and READ ... WRITE ones in shellstate.h).
PROPS="$(grep -oE 'Q_PROPERTY\([A-Za-z]+ [A-Za-z]+ (MEMBER|READ [A-Za-z]+ WRITE)' modules/core/src/shellstate.h | awk '{print $2}' | sort -u)"

status=0
for dir in modules/*/; do
    m="$(basename "$dir")"
    [ "$m" = core ] && continue
    [ -d "$dir/qml" ] || continue
    readme="$dir/README.md"
    allowed=""
    if [ -f "$readme" ]; then
        line="$(grep -m1 '^Writes:' "$readme" || true)"
        for p in $PROPS; do
            if printf '%s\n' "$line" | grep -qE "(^|[^A-Za-z])$p([^A-Za-z]|\$)"; then
                allowed="$allowed $p"
            fi
        done
    fi
    files="$(find "$dir/qml" -name '*.qml' -o -name '*.js' 2>/dev/null)"
    [ -n "$files" ] || continue
    # shellcheck disable=SC2086
    writes="$( {
        grep -hoE 'ShellState\.[A-Za-z]+[[:space:]]*=[^=][^;]*' $files \
            | grep -vE 'ShellState\.[A-Za-z]+Open[[:space:]]*=[[:space:]]*false' \
            | sed -E 's/ShellState\.([A-Za-z]+).*/\1/' || true
        for f in $files; do
            awk '/target:[[:space:]]*ShellState([^A-Za-z]|$)/ { n = 4 }
                 n > 0 { if (match($0, /property:[[:space:]]*"[A-Za-z]+"/)) {
                             s = substr($0, RSTART, RLENGTH); sub(/property:[[:space:]]*"/, "", s); sub(/"/, "", s); print s; n = 0
                         } else n-- }' "$f"
        done
    } | sort -u )"
    for w in $writes; do
        case " $allowed " in
            *" $w "*) ;;
            *)
                echo "legal.shellstate_writes: module '$m' writes ShellState.$w, which its README 'Writes:' line does not list" >&2
                grep -rnE "ShellState\.$w[[:space:]]*=[^=]|property:[[:space:]]*\"$w\"" "$dir/qml" >&2 || true
                status=1
                ;;
        esac
    done
done
[ $status -eq 0 ] && echo "legal.shellstate_writes: clean"
exit $status
