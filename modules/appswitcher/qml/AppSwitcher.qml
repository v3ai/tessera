// STUB — Tessera.AppSwitcher / AppSwitcher. See ../README.md for the contract.
// Minimal: home indicator + "swipe up from the bottom edge goes home".
import QtQuick
import Tessera.Core

Item {
    id: root

    // The pill at the bottom while an app is in the foreground.
    Rectangle {
        id: homeIndicator
        objectName: "homeIndicator"
        visible: ShellState.appVisible && !ShellState.locked && !ShellState.appFullscreen
        width: 134
        height: 5
        radius: 2.5
        color: Theme.onWallpaper
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
    }

    EdgeSwipeArea {
        id: homeGesture
        objectName: "homeGesture"
        name: "home"
        edge: EdgeSwipeArea.BottomEdge
        enabled: !ShellState.locked && ShellState.setupComplete
        onReleased: (velocity) => {
            if (distance > 60 || velocity > 600)
                ShellState.goHome()
        }
    }
    // TODO(appswitcher): swipe-up-and-hold -> card switcher, swipe along the
    // bottom edge -> previous/next app, interruptible springs throughout.
}
