// CallButton - round toggle used on the in-call screen (mute, keypad, speaker, hold).
import QtQuick
import Tessera.Core

Item {
    id: root

    property string icon
    property string text
    property bool checked: false
    property color checkedColor: Theme.tileOn
    signal clicked()

    implicitWidth: CallStyle.buttonSize + Theme.spacing.s
    implicitHeight: CallStyle.buttonSize + Theme.spacing.s + CallStyle.captionHeight

    Rectangle {
        id: disc
        width: CallStyle.buttonSize
        height: CallStyle.buttonSize
        radius: CallStyle.buttonSize / 2
        anchors.horizontalCenter: parent.horizontalCenter
        color: root.checked ? root.checkedColor : Theme.tileOff
        scale: area.pressed ? 0.92 : 1.0
        opacity: root.enabled ? 1 : 0.4
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        Icon {
            anchors.centerIn: parent
            name: root.icon
            size: Theme.iconSize.medium
            color: root.checked ? Theme.tileGlyphOn : Theme.tileGlyphOff
        }
    }
    ShellText {
        anchors.top: disc.bottom
        anchors.topMargin: CallStyle.captionGap
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.text
        font: Theme.footnote
        color: Theme.onWallpaper
        opacity: root.enabled ? 1 : 0.4
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: {
            Haptics.selection()
            root.clicked()
        }
    }
}
