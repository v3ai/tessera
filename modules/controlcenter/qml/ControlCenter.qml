// STUB — Tessera.ControlCenter / ControlCenter. See ../README.md for the contract.
// Minimal: pull down from the right part of the top edge opens a blurred panel.
import QtQuick
import Tessera.Core

Item {
    id: root

    readonly property real shown: ShellState.ccOpen ? 1 : Math.max(0, Math.min(1, ShellState.ccProgress))

    EdgeSwipeArea {
        id: pull
        objectName: "ccGesture"
        name: "controlcenter"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.55
        rangeEnd: 1.0
        travel: 260
        enabled: !ShellState.ccOpen && ShellState.setupComplete
        onMoved: ShellState.ccProgress = Math.max(0, progress)
        onReleased: (velocity) => {
            ShellState.ccOpen = progress > 0.35 || velocity > 500
            ShellState.ccProgress = 0
        }
        onCanceled: ShellState.ccProgress = 0
    }

    Item {
        anchors.fill: parent
        visible: root.shown > 0
        opacity: root.shown

        Material {
            anchors.fill: parent
            kind: "overlay"
        }
        TapHandler { onTapped: ShellState.ccOpen = false }

        Placeholder {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.safeArea.top + 40
            width: parent.width - 2 * Theme.margin
            height: 340
            title: "Control Center"
            note: "TODO(controlcenter): connectivity tile, media, toggles, sliders, interactive spring pull"
        }
    }
}
