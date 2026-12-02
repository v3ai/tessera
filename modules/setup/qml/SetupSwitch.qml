// SetupSwitch — toggle with a spring knob. Emits toggled(checked); the owner updates `checked`.
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool checked: false
    signal toggled(bool checked)

    Accessible.role: Accessible.CheckBox
    Accessible.name: root.accessibleName
    Accessible.checkable: true
    Accessible.checked: root.checked
    Accessible.onToggleAction: root.toggled(!root.checked)
    Accessible.onPressAction: root.toggled(!root.checked)
    // Spoken name (the row title next to it).
    property string accessibleName: qsTr("Switch")

    implicitWidth: 51
    implicitHeight: 31
    width: implicitWidth
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? Theme.switchOn : Theme.fill
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    Rectangle {
        id: knob
        width: knobWidth
        height: 27
        radius: 13.5
        y: 2
        color: "white"
        readonly property real knobWidth: tap.pressed ? 31 : 27
        x: root.checked ? root.width - width - 2 : 2
        Behavior on x { SpringBehavior { preset: Motion.snappy } }
        Behavior on width { SpringBehavior { preset: Motion.snappy } }
        border.width: 0.5
        border.color: Qt.rgba(0, 0, 0, 0.08)
    }
    TapHandler {
        id: tap
        onTapped: {
            Haptics.selection()
            root.toggled(!root.checked)
        }
    }
}
