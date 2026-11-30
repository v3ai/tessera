import QtQuick
import Tessera.Kit
import TesseraApp.Music

// "Add to Playlist" sheet: pick an existing playlist or make a new one.
//   PlaylistPicker { id: picker; anchors.fill: parent }
//   picker.pick([trackId, ...])
Sheet {
    id: sheet
    property var trackIds: []
    signal added(string playlistName)

    title: "Add to Playlist"
    detents: ["medium", "large"]
    leading: NavButton {
        text: "Cancel"
        onClicked: sheet.dismiss()
    }

    function pick(ids) {
        trackIds = ids
        present("medium")
    }

    InsetGroupedList {
        anchors.fill: parent
        bottomPadding: KitTheme.safeBottom + KitTheme.spacing.l
        ListSection {
            ListRow {
                objectName: "newPlaylistRow"
                title: "New Playlist…"
                iconName: "plus"
                iconColor: KitTheme.pink
                onClicked: {
                    sheet.dismiss()
                    ask.open("")
                }
            }
        }
        ListSection {
            visible: Library.playlists.length > 0
            Repeater {
                model: Library.playlists
                ListRow {
                    required property var modelData
                    objectName: "pickPlaylist"
                    title: modelData.name
                    value: modelData.count + (modelData.count === 1 ? " song" : " songs")
                    onClicked: {
                        // The rows are rebuilt as soon as the playlist changes: grab what we need first.
                        const picker = sheet
                        const name = modelData.name
                        const target = modelData.id
                        for (const id of picker.trackIds)
                            Library.addToPlaylist(target, id)
                        KitHaptics.notification(KitHaptics.Success)
                        picker.dismiss()
                        picker.added(name)
                    }
                }
            }
        }
    }

    NameSheet {
        id: ask
        anchors.fill: parent
        title: "New Playlist"
        confirmText: "Create"
        placeholder: "Playlist name"
        onAccepted: (name) => {
            Library.createPlaylist(name, sheet.trackIds)
            KitHaptics.notification(KitHaptics.Success)
            sheet.added(name)
        }
    }
}
