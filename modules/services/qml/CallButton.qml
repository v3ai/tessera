// CallButton - 76 pt round toggle of the in-call grid (speaker, mute, keypad, hold,
// message). Rest: white 18 % disc, white glyph; selected: white disc, dark glyph;
// pressed: brighter / slightly see-through and scaled to 0.92; disabled: 35 %.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string icon
    property string text
    property bool checked: false
    property color checkedColor: CallStyle.buttonSelected
    readonly property bool pressed: area.pressed
    signal clicked()

    width: CallStyle.buttonSize
    height: CallStyle.buttonSize
    implicitWidth: CallStyle.buttonSize
    implicitHeight: CallStyle.buttonSize
    opacity: enabled ? 1 : CallStyle.disabledOpacity

    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checked: checked

    Rectangle {
        id: disc
        objectName: "callButtonDisc"
        anchors.fill: parent
        radius: width / 2
        color: root.checked ? (area.pressed ? CallStyle.buttonSelectedPressed : root.checkedColor)
                            : (area.pressed ? CallStyle.buttonRestPressed : CallStyle.buttonRest)
        scale: area.pressed ? 0.92 : 1.0
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        Icon {
            anchors.centerIn: parent
            name: root.icon
            size: CallStyle.inCallGlyph
            color: root.checked ? CallStyle.glyphSelected : CallStyle.glyphOnTint
        }
    }
    ShellText {
        objectName: "callButtonLabel"
        y: parent.height + CallStyle.captionGap
        anchors.horizontalCenter: parent.horizontalCenter
        visible: text.length > 0
        text: root.text
        font: Theme.footnote
        color: CallStyle.glyphOnTint
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -4
        enabled: root.enabled
        onClicked: {
            Haptics.selection()
            root.clicked()
        }
    }
}
