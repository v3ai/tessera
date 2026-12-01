import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

// One playlist: its songs in order; swipe to remove, long press for more.
Page {
    id: page
    objectName: "playlistPage"
    property string playlistId
    // Invokable results do not notify: reading Library.playlists first makes these re-evaluate
    // whenever a playlist changes.
    readonly property var playlist: {
        if (Library.playlists.length < 0)
            return ({})
        return Library.playlistById(playlistId)
    }
    readonly property var tracks: {
        if (Library.playlists.length < 0)
            return []
        return Library.playlistTracks(playlistId)
    }
    title: playlist.name ?? ""

    InsetGroupedList {
        id: list
        objectName: "playlistList"
        anchors.fill: parent
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        Column {
            width: list.width
            spacing: KitTheme.spacing.m
            bottomPadding: KitTheme.spacing.l
            CoverArt {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 180
                height: 180
                radius: KitTheme.radius.medium
                raised: true
                seed: page.playlistId
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: Sections.plural(page.tracks.length, "song", "songs") + (page.playlist.duration > 0 ? " · " + Library.formatTotal(page.playlist.duration) : "")
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
            PlayShuffle {
                width: parent.width
                enabled: page.tracks.length > 0
                onPlay: Player.playTracks(page.tracks, 0)
                onShuffle: Player.shuffleTracks(page.tracks)
            }
        }

        ListSection {
            visible: page.tracks.length > 0
            Repeater {
                model: page.tracks
                TrackRow {
                    required property var modelData
                    required property int index
                    objectName: "playlistTrack"
                    track: modelData
                    showAlbum: true
                    removable: true
                    onRemoveRequested: Library.removeFromPlaylist(page.playlistId, index)
                    onActivated: Player.playTracks(page.tracks, index)
                    onMenuRequested: (x, y) => menu.openFor(modelData, this, x, y, { playlistId: page.playlistId, playlistIndex: index })
                }
            }
        }
    }

    EmptyState {
        objectName: "emptyPlaylist"
        visible: page.tracks.length === 0
        x: 0
        y: page.headerHeight + 260
        width: parent.width
        height: 200
        iconName: "list"
        title: "Empty Playlist"
        message: "Press and hold a song anywhere and choose Add to Playlist."
    }

    TrackMenu {
        id: menu
        anchors.fill: parent
    }
}
