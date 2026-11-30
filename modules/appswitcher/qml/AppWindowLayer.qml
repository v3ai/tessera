// STUB — Tessera.AppSwitcher / AppWindowLayer. See ../README.md for the contract.
// Shows the foreground app window inside Theme.appArea. No animation yet.
import QtQuick
import Tessera.Core

Item {
    id: root

    // Tell clients how big their window is.
    Binding {
        target: AppWindowModel
        property: "windowSize"
        value: Qt.size(Theme.appArea.width, Theme.appArea.height)
    }

    // Opaque backdrop behind the foreground app (covers the status bar strip too).
    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: AppWindowModel.activeWindowId >= 0
    }

    Repeater {
        model: AppWindowModel
        delegate: AppSurfaceView {
            id: view
            required property var model
            required property bool active
            window: model
            x: Theme.appArea.x
            y: Theme.appArea.y
            width: Theme.appArea.width
            height: Theme.appArea.height
            visible: active
            interactive: active
        }
    }
    // TODO(appswitcher): launch zoom from ShellState.launchOrigin, close-to-icon,
    // interactive scaling while the home gesture is in progress.
}
