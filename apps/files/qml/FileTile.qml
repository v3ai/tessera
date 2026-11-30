import QtQuick
import Tessera.Kit
import "FileIcons.js" as FileIcons

// Small leading tile for a ListRow: a thumbnail for images, otherwise a coloured tile with the
// kind's own glyph. It reparents onto the row and covers the row's stock icon tile.
Rectangle {
    id: tile
    property Item row
    property string kind: "other"
    property string path
    property color tint: KitTheme.gray

    parent: row
    z: 5
    x: KitTheme.margin
    y: row ? (row.height - height) / 2 : 0
    width: KitTheme.iconTile
    height: KitTheme.iconTile
    radius: kind === "image" ? 3 : 7
    color: tint
    clip: true

    KitIcon {
        anchors.centerIn: parent
        visible: tile.kind !== "image" || thumb.status !== Image.Ready
        size: 18
        color: "#FFFFFF"
        strokeWidth: 1.9
        name: "folder"
        path: tile.kind === "folder" ? "" : FileIcons.glyph(tile.kind)
        filled: tile.kind === "folder"
    }
    Image {
        id: thumb
        anchors.fill: parent
        source: tile.kind === "image" && tile.path !== "" ? "file://" + tile.path : ""
        sourceSize.width: 96
        sourceSize.height: 96
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: status === Image.Ready
    }
}
