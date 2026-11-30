// STUB — Tessera.Setup / SetupAssistant. See ../README.md for the contract.
import QtQuick
import Tessera.Core

Rectangle {
    id: root
    visible: !ShellState.setupComplete
    color: Theme.background

    // Swallow input while visible.
    MouseArea { anchors.fill: parent }

    Column {
        anchors.centerIn: parent
        spacing: Theme.spacing.xxl
        ShellText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Hello")
            font: Theme.largeTitle
        }
        Rectangle {
            objectName: "getStarted"
            anchors.horizontalCenter: parent.horizontalCenter
            width: 240
            height: 50
            radius: Theme.radius.medium
            color: Theme.accent
            ShellText {
                anchors.centerIn: parent
                text: qsTr("Get Started")
                font: Theme.headline
                color: "white"
            }
            TapHandler { onTapped: ShellState.setupComplete = true }
        }
    }
    // TODO(setup): language, Wi-Fi, appearance, passcode, gestures tutorial pages.
}
