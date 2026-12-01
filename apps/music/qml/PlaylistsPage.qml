import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

Page {
    id: page
    objectName: "playlistsPage"
    title: "Playlists"
    property string pendingDelete
    property string pendingRename

    trailing: NavButton {
        objectName: "newPlaylist"
        iconName: "plus"
        tint: KitTheme.pink
        onClicked: {
            page.pendingRename = ""
            nameSheet.title = "New Playlist"
            nameSheet.confirmText = "Create"
            nameSheet.open("")
        }
    }

    InsetGroupedList {
        id: list
        objectName: "playlistsList"
        anchors.fill: parent
        visible: Library.playlists.length > 0
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        ListSection {
            Repeater {
                model: Library.playlists
                SwipeActions {
                    id: swipe
                    required property var modelData
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => {
                        page.pendingDelete = modelData.id
                        confirm.present()
                        close()
                    }
                    MediaRow {
                        objectName: "playlistRow"
                        isFirst: swipe.isFirst
                        isLast: swipe.isLast
                        cornerRadius: swipe.cornerRadius
                        title: swipe.modelData.name
                        subtitle: Sections.plural(swipe.modelData.count, "song", "songs") + (swipe.modelData.duration > 0 ? " · " + Library.formatTotal(swipe.modelData.duration) : "")
                        seed: swipe.modelData.id
                        art: ""
                        artSize: 56
                        chevron: true
                        onClicked: if (page.stack) page.stack.push(Qt.resolvedUrl("PlaylistPage.qml"), { playlistId: swipe.modelData.id })
                        onLongPressed: (x, y) => {
                            menu.target = swipe.modelData.id
                            menu.popupFrom(this, x, y, [
                                { text: "Rename", icon: "pencil" },
                                { text: "Delete", icon: "trash", destructive: true }])
                        }
                    }
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyPlaylists"
        visible: Library.playlists.length === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight - Chrome.bottomInset
        iconName: "list"
        title: "No Playlists"
        message: "Collect your favourites in a playlist. Press and hold a song to add it."
        actionText: "New Playlist"
        onAction: nameSheet.open("")
    }

    ContextMenu {
        id: menu
        anchors.fill: parent
        property string target
        onTriggered: (i) => {
            if (i === 0) {
                page.pendingRename = target
                nameSheet.title = "Rename Playlist"
                nameSheet.confirmText = "Save"
                nameSheet.open(Library.playlistById(target).name)
            } else {
                page.pendingDelete = target
                confirm.present()
            }
        }
    }
    ActionSheet {
        id: confirm
        anchors.fill: parent
        title: "Delete this playlist?"
        message: "The songs stay in your library."
        actions: [{ text: "Delete Playlist", destructive: true }]
        onTriggered: (i) => {
            Library.deletePlaylist(page.pendingDelete)
            KitHaptics.notification(KitHaptics.Warning)
        }
    }
    NameSheet {
        id: nameSheet
        objectName: "nameSheet"
        anchors.fill: parent
        title: "New Playlist"
        placeholder: "Playlist name"
        onAccepted: (name) => {
            if (page.pendingRename !== "")
                Library.renamePlaylist(page.pendingRename, name)
            else
                Library.createPlaylist(name)
        }
    }
}
