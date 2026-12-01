// GlassCard - a translucent rounded card over the sky, with a small icon + caption header.
//   GlassCard { title: "Hourly forecast"; iconName: "clock"; Item { ... } }
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Item {
    id: card
    property string title
    property string iconName
    property real bottomPadding: 12
    default property alias content: body.data
    readonly property real headerHeight: title !== "" ? 34 : 0
    readonly property real bodyHeight: height - headerHeight    // for fixed-height tiles
    implicitHeight: headerHeight + body.childrenRect.height + bottomPadding
    width: parent ? parent.width : 361

    Rectangle {
        anchors.fill: parent
        radius: KitTheme.radius.large
        color: KitTheme.dark ? Sky.glassDark : Sky.glass
        border.width: KitTheme.hairline
        border.color: Sky.hairline
    }
    Row {
        visible: card.title !== ""
        x: 14
        height: card.headerHeight
        spacing: 6
        KitIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: card.iconName !== ""
            name: card.iconName
            size: 14
            strokeWidth: 2.2
            color: Sky.inkSecondary
        }
        KitText {
            objectName: "cardTitle"
            anchors.verticalCenter: parent.verticalCenter
            text: card.title.toUpperCase()
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.caption1.pixelSize
            font.weight: Font.Medium
            font.letterSpacing: 0.4
            color: Sky.inkSecondary
        }
    }
    Item {
        id: body
        y: card.headerHeight
        width: parent.width
        height: childrenRect.height
    }
}
