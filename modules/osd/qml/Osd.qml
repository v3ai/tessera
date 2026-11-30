// STUB — Tessera.Osd / Osd. See ../README.md for the contract.
// Minimal: shows the volume level for 1.5 s after a volume key press.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    property string kind: ""   // "volume" | "brightness" | ""

    Connections {
        target: HardwareKeys
        function onVolumeUp() { root.show("volume") }
        function onVolumeDown() { root.show("volume") }
    }
    function show(k) {
        kind = k
        hideTimer.restart()
    }
    Timer { id: hideTimer; interval: 1500; onTriggered: root.kind = "" }

    Placeholder {
        objectName: "osdHud"
        visible: root.kind !== ""
        anchors.left: parent.left
        anchors.leftMargin: Theme.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        width: 64
        height: 180
        title: Math.round(Audio.volume * 100) + "%"
    }
    // TODO(osd): side-pinned volume pill that expands, brightness HUD, ringer/silent banner.
}
