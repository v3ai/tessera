import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitNavigation"
    width: 393
    height: 807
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

    Component {
        id: listPage
        Page {
            title: "Long list"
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
        Page { title: "Plain"; largeTitle: false }
    }
    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: listPage
        }
    }

    // Drag with a few intermediate moves so DragHandlers activate.
    function drag(item, x0, y0, x1, y1, release, delay) {
        mousePress(item, x0, y0)
        const n = 10
        for (let i = 1; i <= n; ++i) {
            mouseMove(item, x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, delay === undefined ? 12 : delay)
        }
        if (release !== false)
            mouseRelease(item, x1, y1)
    }

    function init() {
        KitSettings.clearOverrides()
        KitHaptics.reset()
    }
    function cleanupTestCase() { KitSettings.clearOverrides() }

    function pushed() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        wait(50)
        return nav
    }

    // Motion spec 4.4 / K1: a short drag that rests before lifting cancels (projection 60 pt).
    function test_edgeSwipeRestThenReleaseCancels() {
        const nav = pushed()
        mousePress(nav, 6, 400)
        for (let i = 1; i <= 10; ++i)
            mouseMove(nav, 6 + 6 * i, 400, 60)         // 60 pt over 600 ms
        wait(300)                                       // rest
        mouseRelease(nav, 66, 400)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 2)
        compare(KitHaptics.eventCount, 0)
    }

    // A quick 80 pt flick projects past half the width: pop. No haptic.
    function test_edgeFlickPops() {
        const nav = pushed()
        mousePress(nav, 6, 400)
        for (let i = 1; i <= 6; ++i)
            mouseMove(nav, 6 + 80 * i / 6, 400, 10)     // 80 pt in 60 ms
        mouseRelease(nav, 86, 400)
        tryCompare(nav, "depth", 1, 3000)
        compare(KitHaptics.eventCount, 0)
    }

    // Past 70 % but moving back left when lifting: the swipe is cancelled.
    function test_edgeSwipeMovingBackLeftCancels() {
        const nav = pushed()
        mousePress(nav, 6, 400)
        for (let i = 1; i <= 10; ++i)
            mouseMove(nav, 6 + 29 * i, 400, 20)         // to x = 296 (75 %)
        for (let i = 1; i <= 8; ++i)
            mouseMove(nav, 296 - 5 * i, 400, 16)        // back left at ~300 pt/s for 128 ms
        mouseRelease(nav, 256, 400)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 2)
    }

    // Motion spec 7.1 / K5: with reduce motion a push cross-fades; nothing slides.
    function test_reduceMotionPushCrossFades() {
        KitSettings.setOverride("reduceMotion", true)
        const nav = createTemporaryObject(stackComp, tc)
        const root = nav.currentPage
        const p = nav.push(plainPage, {})
        wait(100)
        verify(p.opacity > 0 && p.opacity < 1, "opacity " + p.opacity)
        compare(p.x, 0)
        compare(root.x, 0)
        tryCompare(p, "opacity", 1, 1000)
        tryCompare(nav, "progress", 1, 1000)
        // Pop by tap fades the page out.
        mouseClick(find(p, "navBack"))
        wait(80)
        compare(p.x, 0)
        verify(p.opacity < 1)
        tryCompare(nav, "depth", 1, 3000)
        compare(nav.currentPage.opacity, 1)
    }

    function test_pushPopAndBackButton() {
        const nav = createTemporaryObject(stackComp, tc)
        compare(nav.depth, 1)
        verify(!nav.currentPage.canGoBack)
        verify(!find(nav.currentPage, "navBack").visible)

        const p = nav.push(plainPage, {})
        compare(nav.depth, 2)
        compare(nav.currentPage, p)
        tryCompare(nav, "progress", 1, 3000)
        const back = find(p, "navBack")
        verify(back.visible)
        compare(p.effectiveBackTitle, "Long list")

        mouseClick(back)
        tryCompare(nav, "depth", 1, 3000)
        compare(nav.progress, 1)
        compare(nav.currentPage.title, "Long list")
    }

    function test_pushAnimatesWithParallax() {
        const nav = createTemporaryObject(stackComp, tc)
        const root = nav.currentPage
        nav.push(plainPage, {})
        // mid transition: the new page is part way in, the old one moved left by a fraction
        tryVerify(() => nav.progress > 0.2 && nav.progress < 0.95, 2000)
        verify(nav.currentPage.x > 0 && nav.currentPage.x < nav.width)
        verify(root.x < 0 && root.x > -nav.width * 0.31)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.x, 0)
        verify(!root.visible)
    }

    function test_pushDuringPopIsNotDropped() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        nav.pop()
        const p = nav.push(plainPage, { "title": "Again" })
        verify(p !== null)
        compare(nav.depth, 2)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.currentPage.title, "Again")
        compare(nav.depth, 2)
    }

    function test_edgeSwipeBackFollowsFingerAndPops() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        const top = nav.currentPage
        drag(nav, 4, 400, 120, 400, false)
        verify(nav.progress < 0.8 && nav.progress > 0.55, "follows finger 1:1, progress " + nav.progress)
        verify(Math.abs(top.x - 116) < 6, "page x " + top.x)
        verify(nav.busy)
        mouseMove(nav, 280, 400, 12)
        mouseRelease(nav, 280, 400)
        tryCompare(nav, "depth", 1, 3000)
        tryCompare(nav, "busy", false, 3000)
        compare(nav.progress, 1)
    }

    function test_shortEdgeSwipeSnapsBack() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        drag(nav, 4, 400, 60, 400, true, 90)     // slow and short: no flick
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 2)
    }

    function test_swipeBackFromMiddleOfScreenDoesNothing() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        drag(nav, 200, 400, 350, 400)
        wait(100)
        compare(nav.depth, 2)
    }

    function test_popToRoot() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        nav.push(plainPage, { title: "Third" })
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 3)
        nav.popToRoot()
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_largeTitleCollapsesWhileScrolling() {
        const nav = createTemporaryObject(stackComp, tc)
        const page = nav.currentPage
        const list = find(page, "list")
        tryVerify(() => list.topMargin === page.headerHeight, 1000)
        // at rest: large title shown, inline title hidden, no bar background
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        compare(page.collapse, 0)
        compare(find(page, "largeTitle").opacity, 1)
        compare(find(page, "inlineTitle").opacity, 0)
        compare(find(page, "navBarBackground").opacity, 0)

        // scroll by dragging up
        drag(nav, 200, 600, 200, 440)
        tryVerify(() => !list.moving, 4000)
        verify(page.scrollOffset > 20, "scrolled " + page.scrollOffset)
        compare(page.collapse, 1)
        compare(find(page, "largeTitle").opacity, 0)
        compare(find(page, "inlineTitle").opacity, 1)
        compare(find(page, "navBarBackground").opacity, 1)

        // half way: both partly visible
        list.contentY = list.originY - list.topMargin + 22
        const c = page.collapse
        verify(c > 0.3 && c < 0.7, "collapse " + c)
        verify(find(page, "largeTitle").opacity < 1)
        verify(find(page, "largeTitle").opacity > 0)

        // back to the top
        page.scrollToTop()
        compare(page.collapse, 0)
    }

    function test_pullDownStretchesLargeTitle() {
        const nav = createTemporaryObject(stackComp, tc)
        const page = nav.currentPage
        const list = find(page, "list")
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        list.contentY = list.originY - list.topMargin - 80
        verify(page.scrollOffset < 0)
        const title = find(page, "largeTitle")
        verify(title.children[0].scale > 1)
    }

    function test_pageWithoutLargeTitleHasInlineTitleAlways() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        compare(find(p, "inlineTitle").opacity, 1)
        verify(!find(p, "largeTitle").visible)
    }

    Component {
        id: tabsComp
        TabBar {
            width: 393
            model: [{ title: "A", icon: "home" }, { title: "B", icon: "mail", badge: 4 }]
        }
    }
    function test_tabBarSelects() {
        const t = createTemporaryObject(tabsComp, tc, { y: 300 })
        let sel = -1
        t.selected.connect((i) => sel = i)
        compare(t.currentIndex, 0)
        mouseClick(find(t, "tab1"))
        compare(t.currentIndex, 1)
        compare(sel, 1)
        compare(KitHaptics.lastEvent, "selection")
        verify(t.height >= 49 + 21)
    }

    Component {
        id: refreshComp
        Item {
            width: 393
            height: 600
            property alias list: flick
            property alias ptr: ptrItem
            Flickable {
                id: flick
                anchors.fill: parent
                contentHeight: 2000
                topMargin: 0
                boundsBehavior: Flickable.DragAndOvershootBounds
            }
            PullToRefresh { id: ptrItem; flickable: flick }
        }
    }
    function test_pullToRefreshFiresOnceWhenPulledFarEnough() {
        const w = createTemporaryObject(refreshComp, tc)
        let n = 0
        w.ptr.refresh.connect(() => n++)
        drag(w, 200, 100, 200, 160)          // short pull: no refresh
        tryVerify(() => !w.list.moving, 3000)
        compare(n, 0)
        mousePress(w, 200, 100)
        for (let i = 1; i <= 12; ++i)
            mouseMove(w, 200, 100 + i * 25, 12)  // long pull
        verify(w.ptr.progress > 0.5)
        mouseRelease(w, 200, 400)
        compare(n, 1)
        w.ptr.refreshing = true
        tryVerify(() => !w.list.moving, 4000)
    }
}
