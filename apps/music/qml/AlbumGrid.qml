import QtQuick
import Tessera.Kit

// A non-scrolling two-column grid of album tiles, for embedding in a list section.
Item {
    id: root
    property var albums: []
    property int columns: 2
    property real gap: KitTheme.spacing.l
    property real sideMargin: KitTheme.margin
    property bool showArtist: true
    readonly property real tileWidth: Math.floor((width - 2 * sideMargin - (columns - 1) * gap) / columns)
    readonly property int rows: Math.ceil(albums.length / columns)
    signal albumClicked(var album)
    signal albumLongPressed(var album, Item tile, real x, real y)

    implicitHeight: rows > 0 ? rows * (tileWidth + 8 + 36) + (rows - 1) * gap + KitTheme.spacing.m * 2 : 0
    height: implicitHeight

    Repeater {
        model: root.albums
        AlbumTile {
            id: tile
            required property var modelData
            required property int index
            objectName: "albumTile"
            album: modelData
            showArtist: root.showArtist
            width: root.tileWidth
            height: width + 8 + 36
            x: root.sideMargin + (index % root.columns) * (root.tileWidth + root.gap)
            y: KitTheme.spacing.m + Math.floor(index / root.columns) * (root.tileWidth + 8 + 36 + root.gap)
            onClicked: root.albumClicked(modelData)
            onLongPressed: (px, py) => root.albumLongPressed(modelData, tile, px, py)
        }
    }
}
