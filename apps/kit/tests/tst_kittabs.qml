import QtQuick
import QtTest
import Tessera.Kit

// Tabs: TabView container, floating TabBar, selection drag, reselect, hidesTabBar.
TestCase {
    id: tc
    name: "KitTabs"
    width: 393
    height: 852
    visible: true
    when: windowShown

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    function init() {
        KitHaptics.reset()
    }

    Component {
        id: listPage
        Page {
            property bool hide: false
            hidesTabBar: hide
            title: "List"
            InsetGroupedList {
                objectName: "list"
                anchors.fill: parent
                ListSection {
                    Repeater {
                        model: 40
                        delegate: ListRow { required property int index; title: "Row " + index }
                    }
                }
            }
        }
    }
    Component {
        id: plainPage
        Page { title: "Detail"; largeTitle: false }
    }
    Component {
        id: hidingPage
        Page { title: "Full screen"; largeTitle: false; hidesTabBar: true }
    }

    property int stacksMade: 0
    Component {
        id: tabsComp
        TabView {
            width: 393
            height: 852
            Tab { title: "Inbox"; icon: "mail"; badge: 3; page: listPage }
            Tab {
                title: "Sent"; icon: "send"
                NavigationStack { objectName: "sentStack"; initialItem: listPage; Component.onCompleted: tc.stacksMade++ }
            }
            Tab { title: "Settings"; icon: "settings"; tint: KitTheme.green; page: listPage }
        }
    }

    function makeTabs() {
        const t = createTemporaryObject(tabsComp, tc)
        tryVerify(() => t.currentStack && t.currentStack.currentPage, 2000)
        wait(100)   // let the root page settle its initial position
        return t
    }
    function tabCentre(t, i) {
        const it = find(t.tabBar, "tab" + i)
        return it.mapToItem(t, it.width / 2, it.height / 2)
    }
    function tapTab(t, i) {
        const p = tabCentre(t, i)
        mouseClick(t, p.x, p.y)
    }

    function test_floatingGeometry() {
        const t = makeTabs()
        const bar = t.tabBar
        const cap = find(bar, "tabCapsule")
        const c = cap.mapToItem(t, 0, 0)
        compare(c.x, KitTheme.floatingInset)
        compare(cap.width, t.width - 2 * KitTheme.floatingInset)
        compare(cap.height, KitTheme.tabCapsuleHeight)
        compare(c.y + cap.height, t.height - KitTheme.floatingInset)
        // equal item widths inside the platter inset
        const w0 = find(bar, "tab0").width
        compare(find(bar, "tab2").width, w0)
        fuzzyCompare(3 * w0, cap.width - 2 * KitTheme.tabPlatterInset, 0.01)
        const plate = find(bar, "selectionPlate")
        verify(plate.visible)
        compare(plate.width, w0)
    }

    function test_contentCreatedLazilyAndKept() {
        stacksMade = 0
        const t = makeTabs()
        compare(stacksMade, 0, "tab 1 not created before it is selected")
        verify(find(t, "tabContent1").item === null)
        tapTab(t, 1)
        compare(t.currentIndex, 1)
        compare(stacksMade, 1)
        tapTab(t, 0)
        tapTab(t, 1)
        compare(stacksMade, 1, "kept alive")
    }

    function test_switchKeepsDepthAndScroll() {
        const t = makeTabs()
        const st0 = t.currentStack
        const list = find(st0.currentPage, "list")
        list.contentY = list.contentY + 300
        wait(50)
        const off = st0.currentPage.scrollOffset
        verify(off > 250, "offset " + off)
        st0.push(plainPage, {})
        tryCompare(st0, "progress", 1, 3000)
        tapTab(t, 1)
        compare(t.currentIndex, 1)
        verify(!find(t, "tabContent0").visible, "instant switch")
        verify(find(t, "tabContent1").visible)
        tapTab(t, 0)
        compare(t.currentStack, st0)
        compare(st0.depth, 2)
        st0.pop()
        tryCompare(st0, "depth", 1, 3000)
        fuzzyCompare(st0.currentPage.scrollOffset, off, 1)
    }

    function test_reselectPopsThenScrollsToTop() {
        const t = makeTabs()
        const st = t.currentStack
        let res = -1
        t.reselected.connect((i) => res = i)
        st.push(plainPage, {})
        tryCompare(st, "progress", 1, 3000)
        tapTab(t, 0)
        compare(res, 0)
        tryCompare(st, "depth", 1, 3000)
        const page = st.currentPage
        const list = find(page, "list")
        list.contentY = list.contentY + 400
        wait(50)
        verify(page.scrollOffset > 300)
        tapTab(t, 0)
        wait(800)
        fuzzyCompare(page.scrollOffset, 0, 1)
        compare(t.currentIndex, 0)
    }

    function test_tapSelectsWithoutHaptic() {
        const t = makeTabs()
        let sel = -1
        t.selected.connect((i) => sel = i)
        const n = KitHaptics.eventCount
        tapTab(t, 2)
        compare(t.currentIndex, 2)
        compare(sel, 2)
        compare(KitHaptics.eventCount, n)
        // the platter springs over to the item
        const plate = find(t.tabBar, "selectionPlate")
        tryVerify(() => Math.abs(plate.x - find(t.tabBar, "tab2").x) < 0.5, 1500)
    }

    function test_dragAcrossBarSelects() {
        const t = makeTabs()
        const a = tabCentre(t, 0)
        const b = tabCentre(t, 2)
        const n = KitHaptics.eventCount
        mousePress(t, a.x, a.y)
        const steps = 12
        for (let i = 1; i <= steps; ++i)
            mouseMove(t, a.x + (b.x - a.x) * i / steps, a.y, 30)
        // the platter follows the finger, enlarged, the content has not switched yet
        compare(t.currentIndex, 0)
        verify(t.tabBar.dragging)
        compare(t.tabBar.highlightedIndex, 2)
        const plate = find(t.tabBar, "selectionPlate")
        tryVerify(() => plate.scale > 1.05, 1000)
        mouseRelease(t, b.x, b.y)
        compare(t.currentIndex, 2)
        compare(KitHaptics.eventCount - n, 2)
        compare(KitHaptics.lastEvent, "selection")
    }

    function test_dragOutOfBarCancels() {
        const t = makeTabs()
        const a = tabCentre(t, 0)
        const b = tabCentre(t, 1)
        mousePress(t, a.x, a.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(t, a.x + (b.x - a.x) * i / 8, a.y, 30)
        compare(t.tabBar.highlightedIndex, 1)
        mouseMove(t, b.x, a.y - 120, 30)
        compare(t.tabBar.highlightedIndex, 0)
        mouseRelease(t, b.x, a.y - 120)
        compare(t.currentIndex, 0)
    }

    function test_hidesTabBarFollowsPushProgress() {
        const t = makeTabs()
        const st = t.currentStack
        const bar = t.tabBar
        const rest = bar.y
        st.push(hidingPage, {})
        tryCompare(st, "progress", 1, 3000)
        fuzzyCompare(bar.y - rest, bar.height, 0.5)
        verify(!bar.visible)
        // half a back swipe shows it half way
        mousePress(st, 4, 400)
        for (let i = 1; i <= 10; ++i)
            mouseMove(st, 4 + (st.width / 2 - 4) * i / 10, 400, 20)
        wait(50)
        const p = st.progress
        verify(p > 0.4 && p < 0.6, "progress " + p)
        fuzzyCompare(bar.y - rest, bar.height * p, 1)
        verify(bar.visible)
        mouseMove(st, st.width - 20, 400, 20)
        mouseRelease(st, st.width - 20, 400)
        tryCompare(st, "depth", 1, 3000)
        tryCompare(bar, "y", rest, 1000)
    }

    function test_pagesKeepContentClearOfTheBar() {
        const t = makeTabs()
        const page = t.currentStack.currentPage
        compare(page.bottomInset, t.tabBar.height)
        const list = find(page, "list")
        compare(list.bottomMargin, t.tabBar.height)
        // scrolled to the end, the last row ends above the capsule
        list.contentY = list.contentHeight + list.bottomMargin - list.height + list.originY
        wait(50)
        const last = list.contentItem.childrenRect
        const end = list.contentItem.mapToItem(t, 0, last.y + last.height).y
        verify(end <= t.tabBar.y + 1, "content ends at " + end + ", bar at " + t.tabBar.y)
        const hiding = t.currentStack.push(hidingPage, {})
        compare(hiding.bottomInset, 0)
    }

    function test_programmaticIndexReachesBar() {
        const t = makeTabs()
        tapTab(t, 1)
        compare(t.tabBar.currentIndex, 1)
        t.currentIndex = 2
        compare(t.tabBar.currentIndex, 2)
        verify(find(t, "tabContent2").item !== null)
    }

    Component {
        id: tooMany
        TabView {
            width: 393; height: 852
            Tab { title: "1"; page: plainPage }
            Tab { title: "2"; page: plainPage }
            Tab { title: "3"; page: plainPage }
            Tab { title: "4"; page: plainPage }
            Tab { title: "5"; page: plainPage }
            Tab { title: "6"; page: plainPage }
        }
    }
    function test_atMostFiveTabs() {
        ignoreWarning(/TabView: at most 5 tabs/)
        const t = createTemporaryObject(tooMany, tc)
        compare(t.count, 5)
        verify(find(t.tabBar, "tab4") !== null)
        compare(find(t.tabBar, "tab5"), null)
    }
}
