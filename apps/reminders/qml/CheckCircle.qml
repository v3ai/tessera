import QtQuick
import Tessera.Kit

// Round completion control: a 1.5 pt ring (tertiary label colour when open, list colour when
// done) with a solid inner dot in the list colour that grows on the bouncy spring. No tick.
Item {
    id: root
    objectName: "checkCircle"
    property bool checked: false
    property color tint: KitTheme.accent
    property real diameter: 22
    property real dotDiameter: 14
    readonly property real dotSize: dot.width
    signal toggled()

    implicitWidth: 44
    implicitHeight: 44
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.name: qsTr("Completed")
    Accessible.onToggleAction: root.toggled()
    Accessible.onPressAction: root.toggled()

    property real fill: checked ? 1 : 0
    Behavior on fill { KitSpringBehavior { preset: KitMotion.bouncy; epsilon: 0.0005 } }

    Rectangle {
        id: ring
        objectName: "checkRing"
        anchors.centerIn: parent
        width: root.diameter
        height: root.diameter
        radius: width / 2
        color: "transparent"
        border.width: 1.5
        border.color: root.checked ? root.tint : KitTheme.tertiaryLabel
        Behavior on border.color { ColorAnimation { duration: KitMotion.fast } }
        Rectangle {
            id: dot
            objectName: "checkDot"
            anchors.centerIn: parent
            width: root.dotDiameter * Math.max(0, root.fill)
            height: width
            radius: width / 2
            color: root.tint
            visible: width > 0.3
        }
    }
    MouseArea {
        anchors.fill: parent
        onClicked: root.toggled()
        onDoubleClicked: root.toggled()
    }
}
