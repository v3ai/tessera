// STUB — Tessera.Search / SearchOverlay. See ../README.md for the contract.
import QtQuick
import Tessera.Core

Item {
    id: root
    readonly property real shown: ShellState.searchOpen ? 1 : Math.max(0, Math.min(1, ShellState.searchProgress))
    visible: shown > 0
    opacity: shown

    Material {
        anchors.fill: parent
        kind: "overlay"
    }
    TapHandler { onTapped: ShellState.searchOpen = false }

    Placeholder {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.safeArea.top + 20
        width: parent.width - 2 * Theme.margin
        height: 120
        title: "Search"
        note: "TODO(search): field + keyboard, app/settings/contact results"
    }
}
