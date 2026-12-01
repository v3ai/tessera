import QtQuick
import Tessera.Kit
import TesseraApp.Music
import "Sections.js" as Sections

// Search tab: artists, albums and songs matching what is typed.
Page {
    id: page
    objectName: "searchPage"
    title: "Search"

    property string query: ""
    readonly property var results: Library.search(query)
    readonly property bool searching: query.trim() !== ""
    readonly property bool none: searching && results.artists.length + results.albums.length + results.songs.length === 0
    function go(file, props) {
        if (page.stack)
            page.stack.push(Qt.resolvedUrl(file), props)
    }
    // Pull the keyboard away when the user scrolls the results.
    Connections {
        target: list
        function onMovementStarted() { field.focus = false }
    }

    InsetGroupedList {
        id: list
        objectName: "searchList"
        anchors.fill: parent
        topPadding: 0
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        Item {
            width: list.width
            height: 52
            SearchField {
                id: field
                objectName: "searchField"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Artists, albums and songs"
                onTextEdited: (t) => page.query = t
            }
        }

        ListSection {
            header: "Artists"
            visible: page.results.artists.length > 0
            Repeater {
                model: page.results.artists.slice(0, 5)
                MediaRow {
                    required property var modelData
                    objectName: "resultArtist"
                    title: modelData.name
                    subtitle: Sections.plural(modelData.albumCount, "album", "albums")
                    art: modelData.art
                    seed: modelData.seed
                    round: true
                    chevron: true
                    onClicked: page.go("ArtistPage.qml", { artistId: modelData.id })
                }
            }
        }
        ListSection {
            header: "Albums"
            visible: page.results.albums.length > 0
            Repeater {
                model: page.results.albums.slice(0, 6)
                MediaRow {
                    required property var modelData
                    objectName: "resultAlbum"
                    title: modelData.title
                    subtitle: modelData.artist
                    art: modelData.art
                    seed: modelData.seed
                    chevron: true
                    onClicked: page.go("AlbumPage.qml", { albumId: modelData.id })
                }
            }
        }
        ListSection {
            header: "Songs"
            visible: page.results.songs.length > 0
            Repeater {
                model: page.results.songs.slice(0, 25)
                TrackRow {
                    required property var modelData
                    required property int index
                    objectName: "resultSong"
                    track: modelData
                    showAlbum: true
                    onActivated: Player.playTracks(page.results.songs, index)
                    onMenuRequested: (x, y) => menu.openFor(modelData, this, x, y)
                }
            }
        }
    }

    EmptyState {
        objectName: "searchHint"
        visible: !page.searching || page.none
        x: 0
        y: page.headerHeight + 52
        width: parent.width
        height: 280
        iconName: "search"
        title: page.none ? "No Results" : "Find Your Music"
        message: page.none ? "Nothing matches “" + page.query.trim() + "”." : "Search across every artist, album and song on this phone."
    }

    TrackMenu {
        id: menu
        anchors.fill: parent
    }
}
