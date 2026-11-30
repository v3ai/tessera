// STUB — Tessera.StatusBar / StatusBar. See ../README.md for the contract.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root
    // Content colour; real module derives it from what is behind (app / wallpaper / sheets).
    property color foreground: Theme.onWallpaper

    Item {
        id: bar
        objectName: "statusBar"
        width: parent.width
        height: Theme.statusBarHeight
        visible: !ShellState.ccOpen && !ShellState.appFullscreen

        ShellText {
            id: clock
            objectName: "clock"
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 34
            text: Clock.time
            font: Theme.statusBar
            color: root.foreground
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 26
            spacing: 6
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "network-wireless-signal-excellent-symbolic"
                visible: Network.wifiConnected
                color: root.foreground
                size: Theme.iconSize.statusBar
            }
            ShellText {
                objectName: "batteryPercent"
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(Battery.level * 100) + "%"
                font: Theme.caption1
                color: root.foreground
            }
        }
    }
    // TODO(statusbar): cellular bars, battery glyph, cutout-aware layout, privacy dots, tap-to-scroll-top.
}
