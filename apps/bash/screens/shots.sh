#!/usr/bin/env bash
# Regenerates the Bash screenshots in apps/bash/screens (build tree apps, scale 2).
#   apps/bash/screens/shots.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BUILD="${BUILD:-$ROOT/build}"
OUT="$ROOT/apps/bash/screens"
export TESSERA_APPLICATIONS_DIRS="$BUILD/share/applications"
SHOT="$BUILD/bin/tessera-shot"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT

# The icon in its three appearances on the shell's tile mask at 180 px (90 pt at scale 2), next to
# neighbours it shares the Home Screen with. Written here, not kept in apps/: shell QML
# (Tessera.Core) would trip apps.imports.
cat > "$tmp/icons.qml" <<'EOF'
import QtQuick
import Tessera.Core

Rectangle {
    color: Theme.dark ? "#1C1C1E" : "#E5E5EA"
    Column {
        anchors.centerIn: parent
        spacing: 24
        Repeater {
            model: ["default", "dark", "tinted"]
            Row {
                required property string modelData
                spacing: 24
                Repeater {
                    model: ["org.tessera.Bash", "org.tessera.Calculator", "org.tessera.Clock", "org.tessera.Settings"]
                    AppIcon {
                        required property string modelData
                        appId: modelData
                        size: 90
                        appearance: parent.modelData
                    }
                }
            }
        }
    }
}
EOF

"$SHOT" --component "$tmp/icons.qml" --size 480x366 --backdrop none --scale 2 --out "$OUT/icon-180.png"
"$SHOT" --state '{"locked":false}' --scale 2 --out "$OUT/home.png"
"$SHOT" --component Tessera.AppLibrary/AppLibrary --dark --scale 2 --out "$OUT/library-dark.png"
