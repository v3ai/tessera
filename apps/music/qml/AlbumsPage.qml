import QtQuick
import Tessera.Kit
import TesseraApp.Music

Page {
    id: page
    objectName: "albumsPage"
    title: "Albums"
    backgroundColor: KitTheme.background

    GridView {
        id: grid
        objectName: "albumsGrid"
        anchors.fill: parent
        model: Library.albums
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        bottomMargin: Chrome.bottomInset + KitTheme.spacing.l
        readonly property real gap: KitTheme.spacing.l
        readonly property real tileWidth: (width - 2 * KitTheme.margin - gap) / 2
        cellWidth: width / 2
        cellHeight: tileWidth + 8 + 36 + gap

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            AlbumTile {
                objectName: "albumTile"
                x: cell.index % 2 === 0 ? KitTheme.margin : cell.width - KitTheme.margin - width
                width: grid.tileWidth
                height: width + 8 + 36
                album: cell.modelData
                onClicked: if (page.stack) page.stack.push(Qt.resolvedUrl("AlbumPage.qml"), { albumId: cell.modelData.id })
            }
        }
    }
}
