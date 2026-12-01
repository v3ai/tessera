// AlbumsPage - user albums as cards, plus the built-in collections (Favorites, Camera, Recently Deleted).
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Page {
    id: page
    objectName: "albumsPage"
    title: "Albums"
    backgroundColor: KitTheme.groupedBackground

    function openCollection(source, albumId, title) {
        if (page.stack)
            page.stack.push(Qt.resolvedUrl("CollectionPage.qml"), { source: source, albumId: albumId, collectionTitle: title, backTitle: "Albums" })
    }

    trailing: NavButton {
        objectName: "newAlbumButton"
        iconName: "plus"
        onClicked: actions.newAlbum([])
    }

    Flickable {
        id: flick
        objectName: "albumsFlick"
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height + KitTheme.tabBarHeight + KitTheme.safeBottom + KitTheme.spacing.xl
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true

        Column {
            id: col
            y: KitTheme.spacing.s
            width: flick.width

            // Section header with See All.
            Item {
                width: parent.width
                height: 34
                KitText {
                    x: KitTheme.margin
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: "My Albums"
                    font: KitTheme.title2
                }
                KitText {
                    id: seeAll
                    objectName: "seeAllAlbums"
                    visible: Library.albums.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: KitTheme.margin
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: "See All"
                    font: KitTheme.body
                    color: KitTheme.accent
                    opacity: seeAllArea.pressed ? 0.5 : 1
                    MouseArea {
                        id: seeAllArea
                        anchors.fill: parent
                        anchors.margins: -8
                        onClicked: {
                            if (page.stack)
                                page.stack.push(Qt.resolvedUrl("AllAlbumsPage.qml"), { backTitle: "Albums" })
                        }
                    }
                }
            }

            // Two rows of 170 pt tiles, scrolling sideways (one row with a single album).
            GridView {
                id: albumRows
                objectName: "albumRows"
                width: parent.width
                readonly property real tile: 170
                readonly property int rows: Library.albums.length > 1 ? 2 : 1
                visible: Library.albums.length > 0
                height: visible ? rows * cellHeight : 0
                flow: GridView.FlowTopToBottom
                cellWidth: tile + 12
                cellHeight: tile + 44 + 12
                leftMargin: KitTheme.margin
                rightMargin: KitTheme.margin - 12
                clip: true
                interactive: contentWidth > width
                boundsBehavior: Flickable.DragAndOvershootBounds
                flickableDirection: Flickable.HorizontalFlick
                model: Library.albums
                delegate: AlbumTile {
                    required property int index
                    required property var modelData
                    objectName: "albumCard" + index
                    album: modelData
                    size: albumRows.tile
                    onClicked: page.openCollection("album", modelData.id, modelData.name)
                }
            }

            // A hint when there are no albums yet.
            Item {
                visible: Library.albums.length === 0
                width: parent.width
                height: visible ? 100 : 0
                KitText {
                    anchors.centerIn: parent
                    width: parent.width - 2 * KitTheme.margin
                    horizontalAlignment: Text.AlignHCenter
                    text: "Tap + to create an album."
                    color: KitTheme.secondaryLabel
                    font: KitTheme.callout
                }
            }

            Item { width: 1; height: KitTheme.spacing.xl }

            KitText {
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                height: 34
                verticalAlignment: Text.AlignVCenter
                text: "Collections"
                font: KitTheme.title2
            }
            Item { width: 1; height: KitTheme.spacing.s }
            ListSection {
                inset: true
                ListRow {
                    objectName: "favoritesRow"
                    iconName: "heart"
                    iconColor: KitTheme.pink
                    title: "Favorites"
                    value: String(Library.favoritesCount)
                    chevron: true
                    onClicked: page.openCollection("favorites", "", "Favorites")
                }
                ListRow {
                    objectName: "cameraRow"
                    iconName: "camera"
                    iconColor: KitTheme.teal
                    title: "Camera"
                    value: String(Library.cameraCount)
                    chevron: true
                    onClicked: page.openCollection("camera", "", "Camera")
                }
                ListRow {
                    objectName: "deletedRow"
                    iconName: "trash"
                    iconColor: KitTheme.orange
                    title: "Recently Deleted"
                    value: String(Library.deletedCount)
                    chevron: true
                    onClicked: page.openCollection("deleted", "", "Recently Deleted")
                }
            }
        }
    }

    PhotoActions {
        id: actions
        anchors.fill: parent
        onAlbumChosen: (id, paths) => page.openCollection("album", id, Library.albumName(id))
    }
}
