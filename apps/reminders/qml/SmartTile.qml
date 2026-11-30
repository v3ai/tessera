import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// Coloured tile of the home grid: round icon, count, name.
Item {
    id: root
    property string title
    property string iconName
    property string iconPath
    property color tint: KitTheme.accent
    property int count: 0
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitWidth: 170
    implicitHeight: 84

    Rectangle {
        id: card
        anchors.fill: parent
        radius: KitTheme.radius.medium + 4
        color: KitTheme.groupedRowBackground
        scale: root.pressed ? 0.96 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
        Rectangle {
            x: 12
            y: 12
            width: 34
            height: 34
            radius: 17
            color: root.tint
            KitIcon {
                anchors.centerIn: parent
                name: root.iconName
                path: root.iconPath
                size: 20
                strokeWidth: 2.2
                color: "#FFFFFF"
            }
        }
        KitText {
            objectName: "tileCount"
            anchors.right: parent.right
            anchors.rightMargin: 14
            y: 8
            text: String(root.count)
            elide: Text.ElideNone
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 30
            font.weight: Font.Bold
        }
        KitText {
            objectName: "tileTitle"
            x: 14
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            width: parent.width - 28
            text: root.title
            font.family: KitTheme.fontFamily
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: KitTheme.secondaryLabel
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
