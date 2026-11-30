#!/usr/bin/env bash
# ctest apps.imports: app QML may only import Tessera.Kit from the Tessera namespace and its own
# TesseraApp.<Module>. Tessera.Core / Tessera.Services would pull compositor-side plugins into
# the app process (they resolve in the build tree, so nothing else would catch it).
#
#   check-imports.sh <repo root>
set -euo pipefail
ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
status=0
for dir in "$ROOT"/apps/*/; do
    name="$(basename "$dir")"
    [ "$name" = "kit" ] && continue
    [ -d "$dir/qml" ] || [ -d "$dir/tests" ] || continue
    camel="$(echo "$name" | sed -E 's/(^|-)([a-z0-9])/\U\2/g')"
    [ "$name" = "_template" ] && camel="Template"
    while IFS= read -r hit; do
        file="${hit%%:*}"; line="${hit#*:}"
        mod="$(echo "$line" | sed -E 's/^[0-9]+:[[:space:]]*import[[:space:]]+([A-Za-z0-9_.]+).*/\1/')"
        case "$mod" in
            Tessera.Kit) ;;
            TesseraApp."$camel") ;;
            Tessera.*|TesseraApp.*) echo "FAIL: $file imports $mod (apps may use Tessera.Kit and their own module only)" >&2; status=1 ;;
        esac
    done < <(grep -rnE '^[[:space:]]*import[[:space:]]+Tessera(App)?\.' "$dir" --include='*.qml' --include='*.js' || true)
done
[ "$status" -eq 0 ] && echo "app imports ok"
exit "$status"
