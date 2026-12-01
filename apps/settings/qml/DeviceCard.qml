import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// The first card of the root list: the phone's name (from About, renamable there) under a large
// device glyph. Tapping it opens About.
ListRow {
    id: card
    objectName: "deviceCard"
    implicitHeight: 76
    chevron: true
    Accessible.role: Accessible.Button
    Accessible.name: SystemInfo.deviceName + ", " + subtitleText.text

    Rectangle {
        parent: card
        id: avatar
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: 60
        height: 60
        radius: 30
        color: KitTheme.secondaryFill
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.path("device")
            size: 34
            strokeWidth: 1.6
            color: KitTheme.secondaryLabel
        }
    }
    Column {
        parent: card
        x: avatar.x + avatar.width + KitTheme.spacing.m
        anchors.verticalCenter: parent.verticalCenter
        width: card.width - x - 2 * KitTheme.margin - 16
        spacing: 2
        KitText {
            objectName: "deviceName"
            width: parent.width
            text: SystemInfo.deviceName
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.title3.pixelSize
            font.weight: Font.DemiBold
        }
        KitText {
            id: subtitleText
            width: parent.width
            text: "Name, software and storage"
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }
}
