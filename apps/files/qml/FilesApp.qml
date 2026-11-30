import QtQuick
import Tessera.Kit

// Two tabs, each with its own navigation stack so a tab keeps its place. The tab bar slides away
// while a folder or preview is pushed (full-height lists, like a document browser).
Item {
    id: root

    property int tab: 1                     // 0 Recents, 1 Browse
    readonly property Item currentStack: tab === 0 ? recentsStack : browseStack
    readonly property bool tabsHidden: currentStack.depth > 1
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

    TabBar {
        id: tabs
        objectName: "tabBar"
        width: parent.width
        y: root.tabsHidden ? parent.height : parent.height - height
        Behavior on y { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.5 } }
        model: [{ title: "Recents", icon: "clock" }, { title: "Browse", icon: "folder" }]
        currentIndex: root.tab
        onSelected: (i) => {
            if (i === root.tab && root.currentStack.depth > 1)
                root.currentStack.popToRoot()
            root.tab = i
        }
    }
}
