#!/bin/sh
# JS-free QML ratchet (GitHub issue #21, option 1). Run by ctest as "legal.js_ratchet".
#
# Imperative JavaScript in QML runs on the compositor's GUI thread; the phone profiles (#16-#20)
# show it in every freeze. Goal: QML is a declarative tree with typed property bindings; state,
# models and logic live in C++ (QAbstractListModel, Q_PROPERTY, Q_INVOKABLE).
#
# Per non-test .qml / .js file under modules/, shell/ and apps/ this counts "JS units":
#   - function declarations (`function name(`), anonymous functions (`function (`) and arrow
#     functions with a block (`=> {`)
#   - multi-statement signal handlers (`onSomething: {`, attached ones such as
#     `Component.onCompleted: {` / `Keys.onPressed: {`, and a `{` on the line after `onX:`)
#   - Qt.callLater(...) and Qt.binding(...) calls
#   - import of a .js library (`import "x.js"`), and +1 for every .js file itself
#   Text after a trailing `// comment` is ignored.
# The count of a file may only go down, and a file not in the baseline must have none.
# Baseline: scripts/js-baseline.txt ("<count> <path>"). After removing JS, lower it:
#     scripts/check-js.sh --update
# (never raise it by hand: move the logic to C++ instead; see AGENTS.md "JS-free QML").
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
BASE=scripts/js-baseline.txt

count_file() {
    awk '
        /^[[:space:]]*\/\// { next }
        {
            sub(/[[:space:]]\/\/.*$/, "")
            # `onX:` alone on a line, the block opens on the next one
            if (pending && $0 ~ /^[[:space:]]*\{/) n++
            pending = ($0 ~ /(^|[[:space:]]|\.)on[A-Z][A-Za-z0-9_]*[[:space:]]*:[[:space:]]*$/)
            n += gsub(/function[[:space:]]*[A-Za-z_0-9]*[[:space:]]*\(/, "&")
            n += gsub(/=>[[:space:]]*\{/, "&")
            n += gsub(/(^|[[:space:]]|\.)on[A-Z][A-Za-z0-9_]*[[:space:]]*:[[:space:]]*\{/, "&")
            n += gsub(/Qt\.callLater[[:space:]]*\(/, "&")
            n += gsub(/Qt\.binding[[:space:]]*\(/, "&")
            n += gsub(/^[[:space:]]*import[[:space:]]+"[^"]*\.js"/, "&")
        }
        END { print n + 0 }
    ' "$1"
}

current() {
    find modules shell apps \( -name '*.qml' -o -name '*.js' \) -not -path '*/tests/*' \
        -not -path '*/build/*' | LC_ALL=C sort | while read -r f; do
        n=$(count_file "$f")
        case "$f" in *.js) n=$((n + 1)) ;; esac
        [ "$n" -gt 0 ] && echo "$n $f"
    done
    return 0
}

if [ "${1:-}" = "--update" ]; then
    tmp=$(mktemp)
    current > "$tmp"
    if [ -f "$BASE" ]; then
        # Lowering only: a file may not go above its old count, and no new files.
        bad=$(awk 'NR==FNR { old[$2] = $1; next } !($2 in old) || $1 > old[$2] { print }' "$BASE" "$tmp")
        if [ -n "$bad" ]; then
            echo "js_ratchet: refusing to raise the baseline for:" >&2
            echo "$bad" >&2
            rm -f "$tmp"
            exit 1
        fi
    fi
    mv "$tmp" "$BASE"
    echo "js_ratchet: baseline written ($(awk '{ s += $1 } END { print s + 0 }' "$BASE") JS units in $(wc -l < "$BASE") files)"
    exit 0
fi

[ -f "$BASE" ] || { echo "js_ratchet: $BASE missing (run --update once)" >&2; exit 2; }
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
current > "$tmp"
bad=$(awk 'NR==FNR { old[$2] = $1; next }
           !($2 in old) { print "new JS in " $2 ": " $1; next }
           $1 > old[$2] { print "more JS in " $2 ": " old[$2] " -> " $1 }' "$BASE" "$tmp")
if [ -n "$bad" ]; then
    echo "$bad" >&2
    echo "js_ratchet: JavaScript added to QML. Move the logic to C++ (AGENTS.md, JS-free QML)." >&2
    exit 1
fi
lower=$(awk 'NR==FNR { cur[$2] = $1; next } !($2 in cur) || cur[$2] < $1 { n++ } END { print n + 0 }' "$tmp" "$BASE")
total=$(awk '{ s += $1 } END { print s + 0 }' "$tmp")
echo "js_ratchet: ok, $total JS units left"
[ "$lower" -gt 0 ] && echo "js_ratchet: $lower files have less JS than the baseline: run scripts/check-js.sh --update"
exit 0
