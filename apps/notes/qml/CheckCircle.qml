import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Round checklist box drawn over the invisible "- [ ] " marker of the editor. The editor sizes
// the touch band (44 pt wide, ending half-way to the neighbouring items, so targets never
// overlap) and tells where the circle's centre sits inside it (`discCenterY`).
Item {
    id: root
    property bool checked: false
    property string label: ""
    property real discCenterY: height / 2
    signal toggled()

    implicitWidth: 44
    implicitHeight: 44

    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onPressAction: area.toggle()

    // Unchecked ring (1.5 pt, tertiary label).
    Rectangle {
        id: ring
        x: (root.width - width) / 2
        y: root.discCenterY - height / 2
        width: 22
        height: 22
        radius: 11
        color: "transparent"
        border.width: 1.5
        border.color: KitTheme.tertiaryLabel
        opacity: root.checked ? 0 : 1
        scale: area.pressed ? 0.88 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    // Checked: tint disc that grows 0.6 -> 1.0 on the bouncy spring, white check mark.
    Rectangle {
        id: disc
        objectName: "checkDisc"
        x: ring.x
        y: ring.y
        width: 22
        height: 22
        radius: 11
        color: NotesTheme.tint
        opacity: root.checked ? 1 : 0
        scale: root.checked ? (area.pressed ? 0.88 : 1) : 0.6
        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

        KitIcon {
            anchors.centerIn: parent
            name: "check"
            size: 14
            strokeWidth: 3
            color: Qt.color("white")
        }
    }
    MouseArea {
        id: area
        objectName: "checkArea"
        anchors.fill: parent
        function toggle() {
            KitHaptics.selection()
            root.toggled()
        }
        onClicked: toggle()
        onDoubleClicked: toggle()
    }
}
