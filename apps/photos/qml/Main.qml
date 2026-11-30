import QtQuick
import Tessera.Kit
import TesseraApp.Photos

// Root of the app: two tabs (Library, Albums), each with its own NavigationStack, a tab bar that
// slides away on detail pages and while selecting, and the full-screen viewer on top of everything.
AppWindow {
    id: win
    title: "Photos"

    property int tab: 0
    readonly property bool tabsGone: UiHost.tabsHidden || (tab === 0 ? libStack.depth : (albumsLoader.item ? albumsLoader.item.depth : 1)) > 1

    Item {
        anchors.fill: parent

        NavigationStack {
            id: libStack
            objectName: "libraryStack"
            anchors.fill: parent
            visible: win.tab === 0
            initialItem: Component { LibraryPage { } }
        }
        // Created on first use (and visible from the start).
        Loader {
            id: albumsLoader
            objectName: "albumsLoader"
            anchors.fill: parent
            active: false
            visible: win.tab === 1
            sourceComponent: NavigationStack {
                objectName: "albumsStack"
                initialItem: Component { AlbumsPage { } }
            }
        }

        KitSpring {
            id: tabSpring
            epsilon: 0.0005
            preset: KitMotion.snappy
        }
        TabBar {
            id: tabs
            objectName: "tabBar"
            width: parent.width
            y: parent.height - height + height * tabSpring.value
            visible: tabSpring.value < 0.999
            model: [{ title: "Library", icon: "list" }, { title: "Albums", icon: "folder" }]
            currentIndex: win.tab
            onSelected: (i) => {
                if (i === win.tab && (i === 0 || albumsLoader.item)) {
                    const st = i === 0 ? libStack : albumsLoader.item
                    if (st.depth > 1)
                        st.popToRoot()
                    else if (st.currentPage)
                        st.currentPage.scrollToTop()
                }
                win.tab = i
                if (i === 1)
                    albumsLoader.active = true
            }
        }
    }

    onTabsGoneChanged: tabSpring.animateTo(tabsGone ? 1 : 0, 0)

    PhotoViewer {
        id: viewer
        anchors.fill: parent
        z: 100
    }
    Component.onCompleted: UiHost.viewer = viewer
}
