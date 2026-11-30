// STUB — Tessera.Notifications / NotificationCenter. See ../README.md for the contract.
// Minimal: pull down from the left part of the top edge toggles a panel.
import QtQuick
import Tessera.Core

Item {
    id: root

    readonly property real shown: ShellState.ncOpen ? 1 : Math.max(0, Math.min(1, ShellState.ncProgress))

    EdgeSwipeArea {
        objectName: "ncGesture"
        name: "notificationcenter"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.0
        rangeEnd: 0.55
        travel: 300
        enabled: !ShellState.ncOpen && !ShellState.locked && ShellState.setupComplete
        onMoved: ShellState.ncProgress = Math.max(0, progress)
        onReleased: (velocity) => {
            ShellState.ncOpen = progress > 0.35 || velocity > 500
            ShellState.ncProgress = 0
        }
        onCanceled: ShellState.ncProgress = 0
    }

    Item {
        anchors.fill: parent
        visible: root.shown > 0
        opacity: root.shown

        Material {
            anchors.fill: parent
            kind: "overlay"
        }
        TapHandler { onTapped: ShellState.ncOpen = false }

        LockScreenNotifications {
            anchors.fill: parent
            anchors.topMargin: Theme.safeArea.top + 120
        }
    }
}
