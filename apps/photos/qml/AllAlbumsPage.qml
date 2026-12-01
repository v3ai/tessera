// AllAlbumsPage - "See All" from Albums: every album in a vertical two-column grid.
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Page {
    id: page
    objectName: "allAlbumsPage"
    title: "My Albums"
    backgroundColor: KitTheme.groupedBackground

    trailing: NavButton {
        objectName: "newAlbumButton"
        iconName: "plus"
        onClicked: actions.newAlbum([])
    }

    GridView {
        id: grid
        objectName: "allAlbumsGrid"
        anchors.fill: parent
        leftMargin: KitTheme.margin
        rightMargin: KitTheme.margin
        bottomMargin: KitTheme.safeBottom + KitTheme.spacing.xl
        readonly property real tile: (width - 2 * KitTheme.margin - KitTheme.spacing.m) / 2
        cellWidth: tile + KitTheme.spacing.m
        cellHeight: tile + 44 + KitTheme.spacing.l
        clip: true
        boundsBehavior: Flickable.DragAndOvershootBounds
        model: Library.albums
        delegate: AlbumTile {
            required property int index
            required property var modelData
            objectName: "allAlbumCard" + index
            album: modelData
            size: grid.tile
            onClicked: {
                if (page.stack)
                    page.stack.push(Qt.resolvedUrl("CollectionPage.qml"),
                                    { source: "album", albumId: modelData.id, collectionTitle: modelData.name, backTitle: "My Albums" })
            }
        }
    }

    PhotoActions {
        id: actions
        anchors.fill: parent
    }
}
