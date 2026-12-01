import QtQuick
import Tessera.Kit

// Round completion checkbox. The fill springs in from the centre, the tick fades with it.
Item {
    id: root
    property bool checked: false
    property color tint: KitTheme.accent
    property real diameter: 24
    signal toggled()

    implicitWidth: 44
    implicitHeight: 44

    property real fill: checked ? 1 : 0
    Behavior on fill { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.0005 } }

    Rectangle {
        id: ring
        anchors.centerIn: parent
        width: root.diameter
        height: root.diameter
        radius: width / 2
        color: "transparent"
        border.width: 1.6
        border.color: root.checked ? root.tint : Qt.rgba(KitTheme.secondaryLabel.r, KitTheme.secondaryLabel.g,
                                                          KitTheme.secondaryLabel.b, 0.75)
        scale: 1 - 0.1 * Math.sin(Math.min(1, Math.max(0, root.fill)) * Math.PI)
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * Math.max(0, root.fill)
            height: width
            radius: width / 2
            color: root.tint
        }
        KitIcon {
            anchors.centerIn: parent
            name: "check"
            size: root.diameter * 0.62
            strokeWidth: 3
            color: Qt.color("white")
            opacity: Math.min(1, Math.max(0, (root.fill - 0.4) / 0.6))
        }
    }
    MouseArea {
        anchors.fill: parent
        onClicked: root.toggled()
        onDoubleClicked: root.toggled()
    }
}
