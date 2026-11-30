// STUB — Tessera.LockScreen / LockScreen. See ../README.md for the contract.
// Minimal: clock, date, notifications, swipe up from the bottom to unlock.
import QtQuick
import Tessera.Core
import Tessera.Wallpaper
import Tessera.Notifications

Item {
    id: root
    visible: ShellState.locked

    Wallpaper {
        anchors.fill: parent
        variant: "lock"
    }

    // Swallow touches so nothing underneath reacts while locked.
    MouseArea { anchors.fill: parent }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.safeArea.top + 40
        spacing: 0
        ShellText {
            objectName: "lockDate"
            anchors.horizontalCenter: parent.horizontalCenter
            text: Clock.longDate
            font: Theme.lockDate
            color: Theme.onWallpaper
        }
        ShellText {
            objectName: "lockClock"
            anchors.horizontalCenter: parent.horizontalCenter
            text: Clock.time
            font: Theme.lockClock
            color: Theme.onWallpaper
        }
    }

    LockScreenNotifications {
        anchors.fill: parent
        anchors.topMargin: Theme.safeArea.top + 230
        anchors.bottomMargin: 110
    }

    ShellText {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        text: qsTr("Swipe up to unlock")
        font: Theme.subheadline
        color: Theme.onWallpaperSecondary
    }

    EdgeSwipeArea {
        objectName: "unlockGesture"
        name: "unlock"
        edge: EdgeSwipeArea.BottomEdge
        thickness: 80
        onReleased: (velocity) => {
            if (distance > 80 || velocity > 600)
                ShellState.locked = false
        }
    }
    // TODO(lockscreen): passcode pad, interactive lockProgress, flashlight/camera
    // buttons, wake-on-power, media player, depth wallpaper.
}
