import QtQuick
import Tessera.Kit

// Round-cornered action tile of the detail screen (Message / Call / Mail).
Item {
    id: root
    property string text
    property string iconName
    property string iconPath
    property bool enabled: true
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitHeight: 62
    opacity: enabled ? 1 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: KitTheme.radius.medium + 2
        color: root.pressed ? KitTheme.pressedFill : KitTheme.groupedRowBackground
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
    }
    Column {
        anchors.centerIn: parent
        spacing: KitTheme.spacing.xs
        KitIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            path: root.iconPath
            size: 22
            color: KitTheme.accent
        }
        KitText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.text
            font: KitTheme.caption1
            color: KitTheme.accent
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: { KitHaptics.selection(); root.clicked() }
    }
}
