import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

// One album: big cover, Play / Shuffle, the track list.
Page {
    id: page
    objectName: "albumPage"
    property string albumId
    readonly property var album: {
        if (Library.albums.length < 0)
            return ({})
        return Library.albumById(albumId)
    }
    readonly property var tracks: album.tracks ?? []
    title: ""
    largeTitle: false

    InsetGroupedList {
        id: list
        objectName: "albumList"
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        Column {
            width: list.width
            spacing: KitTheme.spacing.m
            bottomPadding: KitTheme.spacing.l

            CoverArt {
                objectName: "albumCover"
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(250, list.width - 2 * KitTheme.margin * 2)
                height: width
                radius: KitTheme.radius.medium
                raised: true
                source: page.album.art ?? ""
                seed: page.album.seed ?? ""
            }
            Item { width: 1; height: KitTheme.spacing.xs }
            Column {
                width: parent.width - 2 * KitTheme.margin
                x: KitTheme.margin
                spacing: 2
                KitText {
                    objectName: "albumTitle"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: page.album.title ?? ""
                    font: KitTheme.title2
                }
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: page.album.artist ?? ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 20
                    color: KitTheme.pink
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Chrome.showArtist(page.album.artist)
                    }
                }
                KitText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: (page.album.year > 0 ? page.album.year + " · " : "") + Sections.plural(page.album.trackCount ?? 0, "song", "songs")
                    font: KitTheme.footnote
                    color: KitTheme.secondaryLabel
                }
            }
            PlayShuffle {
                width: parent.width
                enabled: page.tracks.length > 0
                onPlay: Player.playTracks(page.tracks, 0)
                onShuffle: Player.shuffleTracks(page.tracks)
            }
        }

        ListSection {
            footer: Sections.plural(page.tracks.length, "song", "songs") + ", " + Library.formatTotal(page.album.duration ?? 0)
            Repeater {
                model: page.tracks
                TrackRow {
                    required property var modelData
                    required property int index
                    objectName: "albumTrack"
                    track: modelData
                    showNumber: true
                    onActivated: Player.playTracks(page.tracks, index)
                    onMenuRequested: (x, y) => menu.openFor(modelData, this, x, y)
                }
            }
        }
    }

    TrackMenu {
        id: menu
        anchors.fill: parent
        navigate: false
    }
}
