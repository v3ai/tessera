import QtQuick
import Tessera.Kit

// Recents, Browse and Search, each with its own navigation stack so a tab keeps its place. The tab bar stays
// visible while folders are pushed; it steps aside only for the full-screen preview and while
// a folder is in selection mode (its own toolbar takes the bar's place). Pages opt out with
// `hidesTabBar: true`.
Item {
    id: root

    property int tab: 1                     // 0 Recents, 1 Browse, 2 Search
    readonly property Item currentStack: tab === 0 ? recentsStackLoader.item : (tab === 2 ? searchStackLoader.item : browseStack)
    readonly property Item topPage: currentStack ? currentStack.currentPage : null   // (not "currentPage": tests treat that as a stack)
    readonly property bool tabsHidden: topPage !== null && topPage.hidesTabBar === true
    readonly property real tabsHeight: KitTheme.tabBarHeight + KitTheme.safeBottom

    Loader {
        id: recentsStackLoader
        anchors.fill: parent
        visible: root.tab === 0
        // Built when first shown, or right after the app's first frame, and kept from then on.
        readonly property bool due: visible || KitSettings.startupDone
        onDueChanged: if (due) active = true
        Component.onCompleted: if (due) active = true
        active: false
        sourceComponent: NavigationStack {
            objectName: "recentsStack"
            initialItem: Component { RecentsPage { bottomInset: root.tabsHeight } }
        }
    }
    NavigationStack {
        id: browseStack
        objectName: "browseStack"
        anchors.fill: parent
        visible: root.tab === 1
        initialItem: Component { BrowsePage { bottomInset: root.tabsHeight } }
    }

    Loader {
        id: searchStackLoader
        anchors.fill: parent
        visible: root.tab === 2
        // Built when first shown, or right after the app's first frame, and kept from then on.
        readonly property bool due: visible || KitSettings.startupDone
        onDueChanged: if (due) active = true
        Component.onCompleted: if (due) active = true
        active: false
        sourceComponent: NavigationStack {
            objectName: "searchStack"
            initialItem: Component { SearchPage { bottomInset: root.tabsHeight } }
        }
    }

    TabBar {
        id: tabs
        objectName: "tabBar"
        width: parent.width
        y: root.tabsHidden ? parent.height : parent.height - height
        visible: y < parent.height - 0.5
        Behavior on y { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.5 } }
        model: [{ title: "Recents", icon: "clock" }, { title: "Browse", icon: "folder" }, { title: "Search", icon: "search" }]
        currentIndex: root.tab
        onSelected: (i) => {
            if (i === root.tab && root.currentStack.depth > 1)
                root.currentStack.popToRoot()
            root.tab = i
        }
    }
}
