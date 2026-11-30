import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The app UI (a plain Item so tests can create it without a window): Library and Search tabs, a mini player above the tab bar, the full player as a sheet.
Item {
    id: win
    implicitWidth: 393
    implicitHeight: 807

    property int tab: 0
    readonly property alias libraryStack: libraryStack
    readonly property alias searchStack: searchStack
    readonly property alias tabBar: tabBar
    readonly property alias mini: mini
    readonly property alias nowPlaying: np
    readonly property real miniHeight: Player.active ? mini.fullHeight : 0

    Component.onCompleted: Library.load()

    Binding {
        target: Chrome
        property: "bottomInset"
        value: tabBar.height + win.miniHeight
    }

    // Requests from the player sheet and context menus.
    Connections {
        target: Chrome
        function onNowPlayingRequested() { np.open() }
        function onAlbumRequested(id) { win.reveal("AlbumPage.qml", { albumId: id }) }
        function onArtistRequested(id) { win.reveal("ArtistPage.qml", { artistId: id }) }
    }
    function reveal(file, props) {
        np.close()
        tab = 0
        libraryStack.push(Qt.resolvedUrl(file), props)
    }

    Item {
        anchors.fill: parent

        NavigationStack {
            id: libraryStack
            objectName: "libraryStack"
            anchors.fill: parent
            visible: win.tab === 0
            initialItem: Component { LibraryPage { } }
        }
        NavigationStack {
            id: searchStack
            objectName: "searchStack"
            anchors.fill: parent
            visible: win.tab === 1
            initialItem: Component { SearchPage { } }
        }

        MiniPlayer {
            id: mini
            width: parent.width
            y: tabBar.y - height
            visible: Player.active
            opacity: Player.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
            onExpand: np.open()
        }

        MusicTabBar {
            id: tabBar
            objectName: "tabs"
            anchors.bottom: parent.bottom
            width: parent.width
            currentIndex: win.tab
            model: [{ title: "Library", icon: "note" }, { title: "Search", icon: "search" }]
            onSelected: (i) => {
                if (i === win.tab) {
                    // tapping the current tab pops to its root
                    (i === 0 ? libraryStack : searchStack).popToRoot()
                } else {
                    win.tab = i
                }
            }
        }
    }

    NowPlaying {
        id: np
        objectName: "nowPlayingHost"
        anchors.fill: parent
    }
}
