import QtQuick
import Tessera.Kit

// Round selection marker: empty ring, or a filled accent disc with a check.
Item {
    id: root
    property bool checked: false
    implicitWidth: 24
    implicitHeight: 24

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.checked ? KitTheme.accent : "transparent"
        border.width: root.checked ? 0 : 1.5
        border.color: KitTheme.tertiaryLabel
        scale: root.checked ? 1 : 0.92
        Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.0005 } }
        KitIcon {
            anchors.centerIn: parent
            name: "check"
            size: 14
            strokeWidth: 3
            color: "#FFFFFF"
            visible: root.checked
        }
    }
}
