import QtQuick
import Tessera.Kit
import TesseraApp.Music

// Root of the Library tab: the four ways in, then what was added last.
Page {
    id: page
    objectName: "libraryPage"
    title: "Library"

    readonly property var recent: {
        const a = Library.albums.slice()
        a.sort((x, y) => y.year - x.year)
        return a.slice(0, 12)
    }
    function go(file, props) {
        if (page.stack)
            page.stack.push(Qt.resolvedUrl(file), props)
    }

    // Edit: choosing the rows is not built yet; the sheet says so and offers a rescan.
    trailing: Item {
        implicitWidth: Math.max(44, editButton.implicitWidth)
        implicitHeight: 44
        Spinner {
            anchors.centerIn: parent
            visible: Library.scanning
            running: Library.scanning
        }
        NavButton {
            id: editButton
            objectName: "editButton"
            anchors.fill: parent
            visible: !Library.scanning
            text: "Edit"
            tint: KitTheme.pink
            onClicked: editSheet.present()
        }
    }
    ActionSheet {
        id: editSheet
        objectName: "editSheet"
        z: 10
        anchors.fill: parent
        title: "Library"
        message: "Choosing which rows show here is not available yet. Pull the list down to look for new music."
        actions: [{ text: "Look for New Music" }]
        onTriggered: Library.rescan()
    }

    InsetGroupedList {
        id: list
        objectName: "libraryList"
        anchors.fill: parent
        visible: Library.trackCount > 0
        bottomPadding: Chrome.bottomInset + KitTheme.spacing.l

        ListSection {
            inset: false
            CategoryRow {
                objectName: "playlistsRow"
                title: "Playlists"
                glyph: "playlist"
                tint: KitTheme.pink
                value: Library.playlists.length > 0 ? String(Library.playlists.length) : ""
                onClicked: page.go("PlaylistsPage.qml", {})
            }
            CategoryRow {
                objectName: "artistsRow"
                title: "Artists"
                glyph: "mic"
                tint: KitTheme.pink
                value: String(Library.artists.length)
                onClicked: page.go("ArtistsPage.qml", {})
            }
            CategoryRow {
                objectName: "albumsRow"
                title: "Albums"
                glyph: "disc"
                tint: KitTheme.pink
                value: String(Library.albums.length)
                onClicked: page.go("AlbumsPage.qml", {})
            }
            CategoryRow {
                objectName: "songsRow"
                title: "Songs"
                glyph: "note"
                tint: KitTheme.pink
                value: String(Library.trackCount)
                onClicked: page.go("SongsPage.qml", {})
            }
        }

        KitText {
            x: KitTheme.margin + KitTheme.spacing.xs
            width: parent.width - 2 * KitTheme.margin
            text: "Recently Added"
            font.family: KitTheme.fontFamily
            font.pixelSize: 21
            font.weight: Font.Bold
        }
        AlbumGrid {
            objectName: "recentGrid"
            width: list.width
            albums: page.recent
            onAlbumClicked: (album) => page.go("AlbumPage.qml", { albumId: album.id })
        }
    }

    // Pull down to look for new music.
    PullToRefresh {
        objectName: "libraryRefresh"
        flickable: list
        refreshing: Library.scanning
        onRefresh: Library.rescan()
    }

    EmptyState {
        objectName: "emptyLibrary"
        visible: Library.trackCount === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight - Chrome.bottomInset
        iconName: Library.scanning ? "clock" : "folder"
        title: Library.scanning ? "Looking for music…" : "No Music Yet"
        message: Library.scanning ? "This can take a moment the first time." : "Copy songs into the Music folder on this phone and they will show up here."
        actionText: Library.scanning ? "" : "Scan Again"
        onAction: Library.rescan()
    }
}
