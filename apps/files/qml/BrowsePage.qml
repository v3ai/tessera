import QtQuick
import Tessera.Kit

// Browse tab: locations, favourites, quick folders, tags placeholder.
Page {
    id: page
    objectName: "browsePage"
    title: "Browse"
    property real bottomInset: 0

    readonly property var places: FilesBackend.revision >= 0 ? FilesBackend.places() : []
    readonly property var externals: FilesBackend.revision >= 0 ? FilesBackend.externalLocations() : []
    readonly property var favorites: FilesBackend.revision >= 0 ? FilesBackend.favorites() : []

    function tint(name) { return KitTheme[name] !== undefined ? KitTheme[name] : KitTheme.gray }
    function openFolder(path) { page.stack.push(Qt.resolvedUrl("FolderPage.qml"), { "path": path, "bottomInset": page.bottomInset }) }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    InsetGroupedList {
        id: list
        objectName: "browseList"
        anchors.fill: parent
        bottomPadding: page.bottomInset + KitTheme.spacing.l

        ListSection {
            header: "Locations"
            ListRow {
                objectName: "locPhone"
                title: "On This Phone"
                iconName: "home"
                iconColor: KitTheme.blue
                chevron: true
                onClicked: page.openFolder(FilesBackend.home)
            }
            Repeater {
                model: page.externals
                delegate: ListRow {
                    required property var modelData
                    objectName: "locExternal"
                    title: modelData.name
                    subtitle: "Removable storage"
                    iconName: "tray"
                    iconColor: KitTheme.gray
                    chevron: true
                    onClicked: page.openFolder(modelData.path)
                }
            }
            ListRow {
                objectName: "locTrash"
                title: "Recently Deleted"
                iconName: "trash"
                iconColor: KitTheme.gray
                chevron: true
                onClicked: page.openFolder(FilesBackend.trashPath)
            }
        }

        ListSection {
            visible: page.favorites.length > 0
            header: "Favorites"
            Repeater {
                model: page.favorites
                delegate: ListRow {
                    required property var modelData
                    id: favRow
                    objectName: "favorite"
                    title: modelData.name
                    subtitle: modelData.parentName
                    iconName: modelData.icon
                    iconColor: page.tint(modelData.color)
                    chevron: modelData.isDir
                    onClicked: opener.open(modelData.path)
                    onLongPressed: (x, y) => { favMenu.target = modelData.path; favMenu.popupFrom(this, x, y) }
                    FileTile { row: favRow; kind: modelData.kind; path: modelData.path; tint: favRow.iconColor }
                }
            }
        }

        ListSection {
            header: "Folders"
            Repeater {
                model: page.places.slice(1)
                delegate: ListRow {
                    required property var modelData
                    id: placeRow
                    objectName: "place_" + modelData.id
                    title: modelData.name
                    iconName: modelData.icon
                    iconColor: page.tint(modelData.color)
                    chevron: true
                    onClicked: page.openFolder(modelData.path)
                    FileTile {
                        visible: modelData.id === "documents" || modelData.id === "music" || modelData.id === "videos"
                        row: placeRow
                        kind: modelData.id === "music" ? "audio" : (modelData.id === "videos" ? "video" : "text")
                        tint: placeRow.iconColor
                    }
                }
            }
        }

        ListSection {
            header: "Tags"
            footer: "Tags are coming soon. They will let you label files with a colour and find them from here."
            Repeater {
                model: [{ n: "Red", c: "red" }, { n: "Orange", c: "orange" }, { n: "Green", c: "green" },
                        { n: "Blue", c: "blue" }, { n: "Purple", c: "purple" }]
                delegate: ListRow {
                    required property var modelData
                    objectName: "tag_" + modelData.c
                    title: modelData.n
                    iconName: "star"
                    iconColor: page.tint(modelData.c)
                    opacity: 0.55
                    onClicked: toast.show("Tags are not available yet")
                }
            }
        }
    }

    Toast { id: toast; bottomOffset: page.bottomInset + 16 }

    ContextMenu {
        id: favMenu
        anchors.fill: parent
        property string target
        items: [{ text: "Remove from Favorites", icon: "star", destructive: true }]
        onTriggered: FilesBackend.setFavorite(target, false)
    }
}
