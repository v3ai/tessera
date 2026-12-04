import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The app UI (a plain Item so tests can create it without a window): Library and Search tabs, a
// mini player above the tab bar, and the full player as a card that grows out of it. While the card
// is up the content behind scales to 0.94 about its top centre and dims (both follow its progress).
Item {
    id: win
    implicitWidth: 393
    implicitHeight: 807

    property int tab: 0
    readonly property alias libraryStack: libraryStack
    readonly property Item searchStack: searchLoader.item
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

    // Behind the scaled content.
    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: np.progress > 0.001
    }

    Item {
        id: content
        objectName: "musicContent"
        anchors.fill: parent
        transformOrigin: Item.Top
        scale: 1 - 0.06 * KitMotion.clamp(np.progress, 0, 1)

        NavigationStack {
            id: libraryStack
            objectName: "libraryStack"
            anchors.fill: parent
            visible: win.tab === 0
            // A pull on the mini player passes over the lists: they must not take the drag over.
            enabled: !np.dragging
            initialItem: Component { LibraryPage { } }
        }
        Loader {
            id: searchLoader
            anchors.fill: parent
            visible: win.tab === 1
            enabled: !np.dragging
            // Built when first shown, or right after the app's first frame, and kept from then on.
            readonly property bool due: visible || KitSettings.startupDone
            onDueChanged: if (due) active = true
            Component.onCompleted: if (due) active = true
            active: false
            sourceComponent: NavigationStack {
                objectName: "searchStack"
                initialItem: Component { SearchPage { } }
            }
        }

        MiniPlayer {
            id: mini
            width: parent.width
            y: tabBar.y - height
            nowPlaying: np
            // Stays visible (if transparent) while a drag it started runs: hiding it would cancel the grab.
            visible: Player.active && (opacity > 0.001 || np.dragging)
            // Fades out over the first 20 % of the card's progress.
            property real shown: Player.active ? 1 : 0
            Behavior on shown { NumberAnimation { duration: KitMotion.normal } }
            opacity: shown * (1 - KitMotion.clamp(np.progress / 0.2, 0, 1))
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
                    (i === 0 ? libraryStack : searchLoader.item).popToRoot()
                } else {
                    win.tab = i
                }
            }
        }
    }

    // Dim behind the card.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.3 * KitMotion.clamp(np.progress, 0, 1)
        visible: opacity > 0.001
    }

    NowPlayingCard {
        id: np
        anchors.fill: parent
        miniPlayer: mini
    }
}
