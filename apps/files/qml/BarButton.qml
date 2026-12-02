import QtQuick
import Tessera.Kit

// Icon-over-label button of the selection toolbar.
Item {
    id: root
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: root.clicked()
    property string text
    property string iconName
    property bool destructive: false
    signal clicked()

    implicitHeight: KitTheme.tabBarHeight
    opacity: enabled ? (area.pressed ? 0.5 : 1) : 0.35

    Column {
        anchors.centerIn: parent
        spacing: 2
        KitIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            size: 24
            color: root.destructive ? KitTheme.red : KitTheme.accent
        }
        KitText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.text
            font.family: KitTheme.fontFamily
            font.pixelSize: 10
            font.weight: Font.Medium
            color: root.destructive ? KitTheme.red : KitTheme.accent
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
    }
}
