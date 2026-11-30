import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

// One artist: round portrait, Play / Shuffle, albums and songs.
Page {
    id: page
    objectName: "artistPage"
    property string artistId
    // (Invokable results do not notify: read the library lists first so these follow rescans.)
    readonly property var artist: {
        if (Library.artists.length < 0)
            return ({})
        return Library.artistById(artistId)
    }
    readonly property var albums: {
        if (Library.albums.length < 0)
            return []
        return Library.albumsOfArtist(artistId)
    }
    readonly property var songs: {
        if (Library.albums.length < 0)
            return []
        return Library.tracksOfArtist(artistId)
    }
    title: artist.name ?? ""

    InsetGroupedList {
        id: list
        anchors.fill: parent
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        Column {
            width: list.width
            spacing: KitTheme.spacing.m
            bottomPadding: KitTheme.spacing.l
            CoverArt {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 132
                height: 132
                round: true
                raised: true
                source: page.artist.art ?? ""
                seed: page.artist.seed ?? ""
            }
            KitText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: Sections.plural(page.albums.length, "album", "albums") + " · " + Sections.plural(page.songs.length, "song", "songs")
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
            PlayShuffle {
                width: parent.width
                enabled: page.songs.length > 0
                onPlay: Player.playTracks(page.songs, 0)
                onShuffle: Player.shuffleTracks(page.songs)
            }
        }

        ListSection {
            header: "Albums"
            Repeater {
                model: page.albums
                MediaRow {
                    required property var modelData
                    objectName: "artistAlbumRow"
                    title: modelData.title
                    subtitle: (modelData.year > 0 ? modelData.year + " · " : "") + Sections.plural(modelData.trackCount, "song", "songs")
                    art: modelData.art
                    seed: modelData.seed
                    artSize: 56
                    chevron: true
                    onClicked: if (page.stack) page.stack.push(Qt.resolvedUrl("AlbumPage.qml"), { albumId: modelData.id })
                }
            }
        }
        ListSection {
            header: "Songs"
            Repeater {
                model: page.songs.slice(0, 10)
                TrackRow {
                    required property var modelData
                    required property int index
                    objectName: "artistSong"
                    track: modelData
                    showAlbum: true
                    onActivated: Player.playTracks(page.songs, index)
                    onMenuRequested: (x, y) => menu.openFor(modelData, this, x, y)
                }
            }
        }
    }

    TrackMenu {
        id: menu
        anchors.fill: parent
    }
}
