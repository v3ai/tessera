import QtQuick
import Tessera.Kit

// Recents, Browse and Search, each with its own navigation stack so a tab keeps its place. The tab bar stays
// visible while folders are pushed; it steps aside only for the full-screen preview and while
// a folder is in selection mode (its own toolbar takes the bar's place). Pages opt out with
// `hidesTabBar: true`.
Item {
    id: root

    property int tab: 1                     // 0 Recents, 1 Browse, 2 Search
    readonly property Item currentStack: tab === 0 ? recentsStack : (tab === 2 ? searchStack : browseStack)
    readonly property Item topPage: currentStack.currentPage   // (not "currentPage": tests treat that as a stack)
    readonly property bool tabsHidden: topPage !== null && topPage.hidesTabBar === true
    readonly property real tabsHeight: KitTheme.tabBarHeight + KitTheme.safeBottom

    NavigationStack {
        id: recentsStack
        objectName: "recentsStack"
        anchors.fill: parent
        visible: root.tab === 0
        initialItem: Component { RecentsPage { bottomInset: root.tabsHeight } }
    }
    NavigationStack {
        id: browseStack
        objectName: "browseStack"
        anchors.fill: parent
        visible: root.tab === 1
        initialItem: Component { BrowsePage { bottomInset: root.tabsHeight } }
    }

    NavigationStack {
        id: searchStack
        objectName: "searchStack"
        anchors.fill: parent
        visible: root.tab === 2
        initialItem: Component { SearchPage { bottomInset: root.tabsHeight } }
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
