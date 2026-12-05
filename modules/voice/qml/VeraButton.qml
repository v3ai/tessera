// VeraButton: a capsule button for the reply card (Search the web, Unlock, Settings, Dismiss).
import QtQuick
import Tessera.Core

Item {
    id: button
    property string text
    property bool prominent: false
    signal clicked()

    implicitWidth: label.implicitWidth + 2 * Theme.spacing.xl
    implicitHeight: Theme.minTouchTarget
    width: implicitWidth
    height: implicitHeight

    SpringValue { id: press; preset: Motion.press }
    scale: 1 - 0.05 * press.value

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: button.prominent ? Theme.accent : Theme.fill
    }
    ShellText {
        id: label
        anchors.centerIn: parent
        text: button.text
        textStyle: "callout"
        emphasized: true
        color: button.prominent ? Theme.onWallpaper : Theme.accent
    }
    MouseArea {
        anchors.fill: parent
        onPressedChanged: press.animateTo(pressed ? 1 : 0)
        onClicked: { Haptics.selection(); button.clicked() }
    }
    Accessible.role: Accessible.Button
    Accessible.name: button.text
}
