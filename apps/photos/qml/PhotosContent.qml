import QtQuick
import Tessera.Kit
import TesseraApp.Photos

// Everything inside the Photos window: two tabs (Library, Albums), each with its own
// NavigationStack, a tab bar that slides away on detail pages and while selecting, and the
// full-screen viewer on top. Split from Main.qml so tests can render it in their own window.
Item {
    id: root
    objectName: "photosContent"

    property int tab: 0
    readonly property bool tabsGone: UiHost.tabsHidden || (tab === 0 ? libStack.depth : (albumsLoader.item ? albumsLoader.item.depth : 1)) > 1

    Item {
        anchors.fill: parent

        NavigationStack {
            id: libStack
            objectName: "libraryStack"
            anchors.fill: parent
            visible: root.tab === 0
            initialItem: Component { LibraryPage { } }
        }
        // Created on first use (and visible from the start).
        Loader {
            id: albumsLoader
            objectName: "albumsLoader"
            anchors.fill: parent
            active: false
            visible: root.tab === 1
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
            // The Kit chrome fill is 94 % opaque and meant to sit on a blur; without one (software
            // renderer, no material yet) list text reads through the bar. An opaque backing of the
            // same colour keeps the bar looking like chrome (docs/core-requests/kit-photos.md).
            Rectangle {
                objectName: "tabBarBacking"
                z: -1
                anchors.fill: parent
                color: Qt.rgba(KitTheme.chromeFill.r, KitTheme.chromeFill.g, KitTheme.chromeFill.b, 1)
            }
            currentIndex: root.tab
            onSelected: (i) => {
                if (i === root.tab && (i === 0 || albumsLoader.item)) {
                    const st = i === 0 ? libStack : albumsLoader.item
                    if (st.depth > 1)
                        st.popToRoot()
                    else if (st.currentPage)
                        st.currentPage.scrollToTop()
                }
                root.tab = i
                if (i === 1)
                    albumsLoader.active = true
            }
        }
    }

    onTabsGoneChanged: tabSpring.animateTo(tabsGone ? 1 : 0, 0)

    // The full-screen viewer (more than a thousand items) is not part of the first screen: it
    // is built right after the app's first frame, before a tap on a photo can arrive.
    Loader {
        anchors.fill: parent
        z: 100
        active: KitSettings.startupDone
        onLoaded: UiHost.viewer = item
        sourceComponent: PhotoViewer { }
    }
}
