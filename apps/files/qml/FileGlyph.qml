import QtQuick
import Tessera.Kit
import "FileIcons.js" as FileIcons

// Large file tile for the icon view and the preview fallback: a thumbnail for images,
// otherwise a tinted rounded square (folders get a folder body) with the kind's glyph.
Item {
    id: root
    property string path
    property string kind: "other"
    property string iconName: "copy"
    property string colorName: "teal"
    property real glyphSize: Math.min(width, height) * 0.42
    readonly property color tint: KitTheme[colorName] !== undefined ? KitTheme[colorName] : KitTheme.gray

    implicitWidth: 96
    implicitHeight: 72

    Rectangle {
        visible: root.kind !== "image"
        anchors.fill: parent
        radius: KitTheme.radius.medium
        color: Qt.alpha(root.tint, KitTheme.dark ? 0.28 : 0.16)
        KitIcon {
            anchors.centerIn: parent
            name: root.iconName
            path: root.kind === "folder" ? "" : FileIcons.glyph(root.kind)
            size: root.glyphSize
            strokeWidth: 1.8
            color: root.tint
            filled: root.kind === "folder"
        }
    }
    Rectangle {
        id: frame
        visible: root.kind === "image"
        anchors.fill: parent
        radius: KitTheme.radius.small
        color: KitTheme.dark ? "#2C2C2E" : "#FFFFFF"
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        Image {
            anchors.fill: parent
            anchors.margins: 3
            source: root.kind === "image" && root.path !== "" ? "file://" + root.path : ""
            sourceSize.width: 240
            sourceSize.height: 240
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }
    }
}
