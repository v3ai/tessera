// TabView - tab container: a floating TabBar and one NavigationStack per tab.
//   TabView {
//       anchors.fill: parent
//       Tab { title: "Library"; icon: "list"; page: libraryPage }
//       Tab { title: "Search"; icon: "search"; NavigationStack { initialItem: searchPage } }
//   }
// Each tab's content is created on first selection (all at start with `preload: true`) and kept
// alive: switching is instant and keeps pushed pages and scroll positions. Tapping the selected
// tab pops its stack to the root, or scrolls the root page to the top. A pushed Page with
// `hidesTabBar: true` slides the bar out with the push progress (it follows a back swipe).
// At most 5 tabs; extras are dropped with a warning.
import QtQuick

Item {
    id: root
    default property list<QtObject> tabs
    property int currentIndex: 0
    property bool preload: false
    readonly property Item currentStack: _items[currentIndex] !== undefined ? _items[currentIndex] : null
    readonly property alias tabBar: bar
    // Space the floating bar takes at the bottom (content scrolls underneath it).
    readonly property real barInset: bar.height
    // 0 = bar shown, 1 = slid out (pages with hidesTabBar).
    readonly property real barHidden: _hiddenFor(currentStack)
    signal selected(int index)
    signal reselected(int index)

    readonly property int count: Math.min(tabs.length, 5)
    readonly property bool _kitTabView: true
    property var _items: []           // created content per tab (undefined until first shown)
    property var _visited: []

    implicitWidth: 393
    implicitHeight: 852

    onTabsChanged: if (tabs.length > 5) console.warn("TabView: at most 5 tabs, dropping", tabs.length - 5)

    function _hides(page) { return page && page.hidesTabBar === true ? 1 : 0 }
    function _hiddenFor(stack) {
        if (!stack || stack.pages === undefined || stack.pages.length === 0)
            return 0
        const pages = stack.pages
        const p = stack.progress
        const top = _hides(pages[pages.length - 1])
        const below = pages.length > 1 ? _hides(pages[pages.length - 2]) : 0
        return Math.max(0, Math.min(1, p * top + (1 - p) * below))
    }

    function _visit(i) {
        if (i < 0 || i >= count || _visited[i])
            return
        const v = _visited.slice()
        v[i] = true
        _visited = v
    }
    function _setItem(i, item) {
        const a = _items.slice()
        a[i] = item
        _items = a
    }

    function select(i) {
        if (i < 0 || i >= count)
            return
        if (i === currentIndex) {
            const st = currentStack
            if (st && st.depth !== undefined && st.depth > 1)
                st.popToRoot()
            else if (st && st.currentPage && st.currentPage.scrollToTop)
                st.currentPage.scrollToTop(true)
            reselected(i)
            return
        }
        _visit(i)
        currentIndex = i
        selected(i)
    }

    onCurrentIndexChanged: {
        _visit(currentIndex)
        bar.currentIndex = currentIndex     // the bar assigns its own index on taps
    }
    Component.onCompleted: {
        if (preload)
            for (let i = 0; i < count; ++i)
                _visit(i)
        _visit(currentIndex)
    }

    Repeater {
        model: root.count
        delegate: Loader {
            id: slot
            required property int index
            readonly property QtObject tab: root.tabs[index]
            objectName: "tabContent" + index
            width: root.width
            height: root.height
            active: root._visited[index] === true
            visible: root.currentIndex === index
            sourceComponent: tab.content ? tab.content : stackComponent
            onLoaded: root._setItem(index, item)
            Component {
                id: stackComponent
                NavigationStack { initialItem: slot.tab.page }
            }
        }
    }

    TabBar {
        id: bar
        objectName: "tabBar"
        floating: true
        width: root.width
        y: root.height - height + height * root.barHidden
        visible: root.barHidden < 0.999
        currentIndex: root.currentIndex
        model: {
            const m = []
            for (let i = 0; i < root.count; ++i) {
                const t = root.tabs[i]
                m.push({ title: t.title, icon: t.icon, iconPath: t.iconPath, badge: t.badge, tint: t.tint })
            }
            return m
        }
        onSelected: (i) => root.select(i)   // reselect when i is still the current tab
    }
}
