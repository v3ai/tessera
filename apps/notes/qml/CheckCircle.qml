import QtQuick
import Tessera.Kit

// Round checklist box drawn over the invisible "- [ ] " marker of the editor. Its touch area is
// as high as the text line (boxes of neighbouring lines must not overlap) and 44 pt wide.
Item {
    id: root
    property bool checked: false
    signal toggled()

    implicitWidth: 44
    implicitHeight: 44

    Rectangle {
        id: disc
        anchors.centerIn: parent
        width: 22
        height: 22
        radius: 11
        color: root.checked ? KitTheme.accent : "transparent"
        border.width: root.checked ? 0 : 1.5
        border.color: KitTheme.tertiaryLabel
        scale: area.pressed ? 0.88 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }

        KitIcon {
            anchors.centerIn: parent
            name: "check"
            size: 14
            strokeWidth: 3
            color: Qt.color("white")
            opacity: root.checked ? 1 : 0
            scale: root.checked ? 1 : 0.4
            Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
            Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: {
            KitHaptics.selection()
            root.toggled()
        }
        onDoubleClicked: {
            KitHaptics.selection()
            root.toggled()
        }
    }
}
