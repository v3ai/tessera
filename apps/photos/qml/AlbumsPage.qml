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

            KitText {
                x: KitTheme.margin
                width: parent.width - 2 * KitTheme.margin
                height: 34
                verticalAlignment: Text.AlignVCenter
                text: "My Albums"
                font: KitTheme.title2
            }

            Grid {
                id: grid
                x: KitTheme.margin
                columns: 2
                spacing: KitTheme.spacing.m
                rowSpacing: KitTheme.spacing.l
                readonly property real cardW: (flick.width - 2 * KitTheme.margin - spacing) / 2
                Repeater {
                    model: Library.albums
                    delegate: Item {
                        id: card
                        required property int index
                        required property var modelData
                        objectName: "albumCard" + index
                        width: grid.cardW
                        height: grid.cardW + 44
                        Rectangle {
                            id: cover
                            width: parent.width
                            height: parent.width
                            radius: KitTheme.radius.medium + 2
                            color: KitTheme.tertiaryFill
                            clip: true
                            scale: cardArea.pressed ? 0.96 : 1
                            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                            Image {
                                anchors.fill: parent
                                visible: card.modelData.cover !== ""
                                source: card.modelData.cover
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 420
                                sourceSize.height: 420
                            }
                            KitIcon {
                                anchors.centerIn: parent
                                visible: card.modelData.cover === ""
                                name: "folder"
                                size: 40
                                strokeWidth: 1.5
                                color: KitTheme.tertiaryLabel
                            }
                        }
                        Column {
                            y: cover.height + 6
                            width: parent.width
                            KitText {
                                width: parent.width
                                text: card.modelData.name
                                font: KitTheme.callout
                            }
                            KitText {
                                width: parent.width
                                text: String(card.modelData.count)
                                font: KitTheme.subheadline
                                color: KitTheme.secondaryLabel
                            }
                        }
                        MouseArea {
                            id: cardArea
                            anchors.fill: parent
                            function open() { page.openCollection("album", card.modelData.id, card.modelData.name) }
                            onClicked: open()
                            onDoubleClicked: open()
                        }
                    }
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
