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

    // An edge-to-edge window: the status bar covers the top 44 pt, the home indicator 34 pt.
    Component {
        id: edgeStackComp
        Item {
            width: 393
            height: 851
            KitSafeArea.top: 44
            KitSafeArea.bottom: 34
            property alias nav: edgeNav
            NavigationStack {
                id: edgeNav
                anchors.fill: parent
                initialItem: listPage
            }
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
        // Sample every frame of the fade, not one moment after a fixed wait (slow hosts).
        let between = 0, slid = false
        const watch = () => {
            if (p.opacity > 0 && p.opacity < 1)
                between++
            if (p.opacity < 1 && (p.x !== 0 || root.x !== 0))   // the finished push parks the root
                slid = true
        }
        p.opacityChanged.connect(watch)
        p.xChanged.connect(watch)
        root.xChanged.connect(watch)
        tryCompare(p, "opacity", 1, 1000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 1000 * KitSettings.timeoutScale)
        p.opacityChanged.disconnect(watch)
        p.xChanged.disconnect(watch)
        root.xChanged.disconnect(watch)
        verify(between > 0, "no cross-fade frame")
        verify(!slid, "a page slid during the fade")
        // Pop by tap fades the page out.
        mouseClick(find(p, "navBack"))
        wait(80)
        compare(p.x, 0)
        verify(p.opacity < 1)
        tryCompare(nav, "depth", 1, 3000)
        compare(nav.currentPage.opacity, 1)
    }

    // ---- bottom toolbar
    Component {
        id: toolbarPage
        Page {
            title: "Folders"
            toolbar: [
                NavButton { objectName: "tbFolder"; iconName: "folder"; accessibleName: "New folder" },
                BarSpacer { flexible: true },
                NavButton { objectName: "tbShare"; iconName: "share"; accessibleName: "Share" },
                NavButton { objectName: "tbEdit"; iconName: "pencil"; accessibleName: "Compose" }
            ]
            InsetGroupedList {
                objectName: "list"
                anchors.fill: parent
                ListSection {
                    Repeater {
                        model: 30
                        delegate: ListRow { required property int index; title: "Row " + index }
                    }
                }
            }
        }
    }
    Component {
        id: toolbarStack
        NavigationStack { width: 393; height: 807; initialItem: toolbarPage }
    }
    function test_toolbarLayoutAndInset() {
        const nav = createTemporaryObject(toolbarStack, tc)
        const page = nav.currentPage
        tryVerify(() => page.hasToolbar, 1000)
        wait(50)
        const tb = find(page, "toolbar")
        const top = tb.mapToItem(nav, 0, 0).y
        compare(top + tb.height, nav.height - KitTheme.floatingInset)
        compare(tb.height, KitTheme.bottomBarHeight)
        const list = find(page, "list")
        compare(list.bottomMargin, nav.height - top + 8)
        // leading circle at the inset, trailing pair ends at W - inset, 48 pt circles
        const f = find(page, "tbFolder")
        compare(f.mapToItem(nav, 0, 0).x, KitTheme.floatingInset)
        compare(f.width, KitTheme.bottomBarHeight)
        const e = find(page, "tbEdit")
        compare(e.mapToItem(nav, e.width, 0).x, nav.width - KitTheme.floatingInset)
        const s = find(page, "tbShare")
        compare(s.x + s.width, e.x, "share and compose share one capsule")
        let clicks = 0
        e.clicked.connect(() => clicks++)
        mouseClick(e)
        compare(clicks, 1)
    }
    function test_toolbarSlidesWithItsPage() {
        const nav = createTemporaryObject(toolbarStack, tc)
        const root = nav.currentPage
        tryVerify(() => root.hasToolbar, 1000)
        const tb = find(root, "toolbar")
        nav.push(plainPage, {})
        tryVerify(() => nav.progress > 0.4 && nav.progress < 0.7, 2000)
        // the plain page has no toolbar: the root's toolbar moves with the root page
        fuzzyCompare(tb.mapToItem(nav, 0, 0).x, root.x, 0.5)
        verify(root.x < -10)
        compare(tb.opacity, 1)
        tryCompare(nav, "progress", 1, 3000)
        // both pages with a toolbar: it stays in place and cross-fades
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        const second = nav.push(toolbarPage, {})
        tryVerify(() => nav.progress > 0.3 && nav.progress < 0.7, 2000)
        const tb2 = find(second, "toolbar")
        compare(tb2.mapToItem(nav, 0, 0).x, 0)
        compare(tb.mapToItem(nav, 0, 0).x, 0)
        verify(tb.opacity < 1)
        tryCompare(nav, "progress", 1, 3000)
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

    Component {
        id: gesturePage
        Page {
            title: "Gestures"
            largeTitle: false
            property alias slider: sliderItem
            property alias swipe: swipeItem
            Column {
                y: 100
                width: parent.width
                SwipeActions {
                    id: swipeItem
                    objectName: "swipeRow"
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    ListRow { title: "Swipe me" }
                }
                Item { width: 1; height: 100 }
                Slider { id: sliderItem; x: 40; width: 300; from: 0; to: 1; value: 0.1 }
            }
        }
    }

    function test_contentSwipeBackFromMiddlePops() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        drag(nav, 200, 400, 350, 400, false, 20)
        verify(nav.progress < 0.8, "follows the finger " + nav.progress)
        mouseRelease(nav, 350, 400)
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_contentSwipeLeavesSwipeRowsSlidersAndDiagonals() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(gesturePage, {})
        tryCompare(nav, "progress", 1, 3000)
        wait(100)
        // drag right on a swipe-actions row: no back swipe
        const row = p.swipe
        const r = row.mapToItem(nav, row.width / 2, row.height / 2)
        drag(nav, 120, r.y, 300, r.y, true, 20)
        wait(400)
        compare(nav.depth, 2)
        compare(nav.progress, 1)
        // the slider moves instead of popping
        const s0 = p.slider.value
        const sp = p.slider.mapToItem(nav, p.slider.width * 0.1, p.slider.height / 2)
        drag(nav, sp.x, sp.y, sp.x + 150, sp.y, true, 20)
        wait(300)
        compare(nav.depth, 2)
        verify(p.slider.value > s0 + 0.2, "slider " + p.slider.value)
    }

    function test_edgeStripOnSwipeRowStillPops() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(gesturePage, {})
        tryCompare(nav, "progress", 1, 3000)
        wait(100)
        const row = p.swipe
        const r = row.mapToItem(nav, 0, row.height / 2)
        drag(nav, 6, r.y, 300, r.y, true, 20)
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_diagonalDragScrollsListAndDoesNotPop() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(listPage, {})
        tryCompare(nav, "progress", 1, 3000)
        const list = find(p, "list")
        tryVerify(() => Math.abs(p.scrollOffset) < 1, 2000)
        drag(nav, 150, 600, 300, 450, true, 20)
        tryVerify(() => !list.moving, 3000)
        compare(nav.depth, 2)
        compare(nav.progress, 1)
        verify(p.scrollOffset > 20, "scrolled " + p.scrollOffset)
    }

    function test_backGestureOffOnPage() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(plainPage, {})
        p.backGesture = false
        tryCompare(nav, "progress", 1, 3000)
        drag(nav, 4, 400, 300, 400)
        drag(nav, 200, 400, 380, 400)
        wait(300)
        compare(nav.depth, 2)
    }

    function test_repeatedPopsLandAtRoot() {
        const nav = createTemporaryObject(stackComp, tc)
        for (let i = 0; i < 3; ++i) {
            nav.push(plainPage, { title: "P" + i })
            tryCompare(nav, "progress", 1, 3000)
        }
        compare(nav.depth, 4)
        nav.pop()
        wait(30)
        nav.pop()
        wait(30)
        nav.pop()
        tryVerify(() => nav.depth === 1 && !nav.busy, 3000)
        compare(nav.currentPage.title, "Long list")
        compare(nav.currentPage.x, 0)
        compare(nav.progress, 1)
    }

    function test_backTapsDuringPopAreNotDropped() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, { title: "A" })
        tryCompare(nav, "progress", 1, 3000)
        const b = nav.push(plainPage, { title: "B" })
        tryCompare(nav, "progress", 1, 3000)
        mouseClick(find(b, "navBack"))
        wait(40)
        mouseClick(find(b, "navBack"))
        tryVerify(() => nav.depth === 1 && !nav.busy, 3000)
    }

    function test_edgeSwipeGrabsPopInFlight() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        nav.pop()
        tryVerify(() => nav.progress < 0.8, 2000)
        const p0 = nav.progress
        mousePress(nav, 4, 400)
        mouseMove(nav, 10, 400, 10)
        mouseMove(nav, 20, 400, 10)
        mouseMove(nav, 30, 400, 10)
        // grabbed: no longer animating to 0, holds still while the finger does
        const p1 = nav.progress
        verify(p1 > 0.05 && p1 <= p0 + 0.01, "grabbed at " + p0 + " now " + p1)
        wait(150)
        verify(Math.abs(nav.progress - p1) < 0.02, "held at " + p1 + " now " + nav.progress)
        // Drag back left until the page is well past half way in: then the release keeps it
        // whatever the release velocity reads. On a slow host the pop runs further before the
        // grab, a fixed 0.2 w could leave the page short of half way, and when the host took
        // over 80 ms to lift the finger (release velocity 0) the pop went on (QEMU: depth 1).
        const backX = 30 - Math.max(0.2, 0.8 - p1) * nav.width
        mouseMove(nav, backX, 400, 10)
        wait(50)
        verify(nav.progress > Math.max(p1 + 0.1, 0.7), "follows finger " + nav.progress)
        mouseRelease(nav, backX, 400)
        tryVerify(() => !nav.busy, 3000)
        compare(nav.depth, 2)
        compare(nav.progress, 1)
    }

    function test_backSwipeCommitPlaysNoHaptic() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, {})
        tryCompare(nav, "progress", 1, 3000)
        const n = KitHaptics.eventCount
        drag(nav, 4, 400, 300, 400)
        tryCompare(nav, "depth", 1, 3000)
        compare(KitHaptics.eventCount, n)
    }

    function test_popToAndPagesList() {
        const nav = createTemporaryObject(stackComp, tc)
        const a = nav.push(plainPage, { title: "A" })
        tryCompare(nav, "progress", 1, 3000)
        nav.push(plainPage, { title: "B" })
        tryCompare(nav, "progress", 1, 3000)
        nav.push(plainPage, { title: "C" })
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.pages.length, 4)
        nav.popTo(a)
        tryVerify(() => nav.depth === 2 && !nav.busy, 3000)
        compare(nav.currentPage, a)
    }

    function test_doubleTapPushesOnce() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, { title: "X" })
        nav.push(plainPage, { title: "X" })
        compare(nav.depth, 2)
        tryCompare(nav, "progress", 1, 3000)
    }

    Component {
        id: barPage
        Page {
            title: "Bar"
            largeTitle: false
            trailing: [
                NavButton { objectName: "share"; iconName: "share"; accessibleName: "Share" },
                NavButton { objectName: "add"; iconName: "plus"; accessibleName: "Add" },
                NavButton { objectName: "done"; text: "Done"; prominent: true }
            ]
        }
    }

    function test_barCrossFadesDuringPush() {
        const nav = createTemporaryObject(stackComp, tc)
        const root = nav.currentPage
        const p = nav.push(barPage, {})
        // drive the transition by hand: back swipe to p = 0.5 and 0.25
        tryCompare(nav, "progress", 1, 3000)
        mousePress(nav, 4, 400)
        for (let i = 1; i <= 10; ++i)
            mouseMove(nav, 4 + i * (nav.width * 0.5) / 10, 400, 15)
        fuzzyCompare(nav.progress, 0.5, 0.06)
        verify(p._barOpacity < 0.15, "incoming trailing faded " + p._barOpacity)
        verify(root._barOpacity < 0.15, "outgoing faded " + root._barOpacity)
        mouseMove(nav, 4 + nav.width * 0.25, 400, 15)
        fuzzyCompare(nav.progress, 0.75, 0.06)
        fuzzyCompare(p._barOpacity, 0.5, 0.15)
        mouseMove(nav, 10, 400, 15)
        mouseRelease(nav, 10, 400)
        tryCompare(nav, "progress", 1, 3000)
        compare(nav.depth, 2)
        // the bar does not slide with the page: trailing group ends at W - 16
        const done = find(p, "done")
        const pos = done.mapToItem(nav, done.width, 0)
        fuzzyCompare(pos.x, nav.width - 16, 1)
        compare(find(p, "navBack").width, 44)
    }

    function test_iconButtonsShareOneCapsule() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(barPage, {})
        tryCompare(nav, "progress", 1, 3000)
        wait(50)
        // share + add in one capsule, Done on its own: two surfaces
        compare(p._trailingGroups.length, 2)
        fuzzyCompare(p._trailingGroups[0].w, 88, 0.5)
        verify(p._trailingGroups[1].prominent)
        const share = find(p, "share"), add = find(p, "add")
        compare(add.x - share.x, 44)
    }

    function test_longTitleElidesWithoutOverlap() {
        const nav = createTemporaryObject(stackComp, tc)
        const p = nav.push(barPage, { title: "A very long page title that goes on and on" })
        tryCompare(nav, "progress", 1, 3000)
        wait(50)
        const t = find(p, "inlineTitle")
        verify(t.truncated, "elided")
        const right = t.mapToItem(nav, t.width, 0).x
        const share = find(p, "share")
        const left = share.mapToItem(nav, 0, 0).x
        verify(right <= left - 4, "title ends " + right + " before trailing " + left)
        const back = find(p, "navBack")
        verify(t.mapToItem(nav, 0, 0).x >= back.mapToItem(nav, back.width, 0).x + 4)
    }

    function test_backButtonLongPressMenuPopsTo() {
        const nav = createTemporaryObject(stackComp, tc)
        nav.push(plainPage, { title: "A" })
        tryCompare(nav, "progress", 1, 3000)
        nav.push(plainPage, { title: "B" })
        tryCompare(nav, "progress", 1, 3000)
        const c = nav.push(plainPage, { title: "C" })
        tryCompare(nav, "progress", 1, 3000)
        const back = find(c, "navBack")
        mousePress(back)
        wait(900)
        mouseRelease(back)
        const menu = find(c, "backMenu")
        verify(menu !== null)
        tryVerify(() => menu.visible, 1000)
        compare(c._menuPages.length, 3)
        compare(c._menuPages[2].title, "Long list")
        menu.triggered(2)
        tryVerify(() => nav.depth === 1 && !nav.busy, 3000)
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
        // at rest: large title shown, inline title hidden, no edge effect
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        compare(page.collapse, 0)
        const title = find(page, "largeTitle")
        const inline = find(page, "inlineTitle")
        compare(title.opacity, 1)
        compare(inline.opacity, 0)
        compare(find(page, "navBarBackground").opacity, 0)
        verify(!page.inlineTitleShown)

        // scroll by dragging up
        drag(nav, 200, 600, 200, 440)
        tryVerify(() => !list.moving, 4000)
        verify(page.scrollOffset > 40, "scrolled " + page.scrollOffset)
        compare(page.collapse, 1)
        verify(page.inlineTitleShown)
        tryCompare(inline, "opacity", 1, 1000)
        compare(find(page, "navBarBackground").opacity, 1)

        page.scrollToTop()
        tryCompare(inline, "opacity", 0, 1000)
        // s = 22: the title moves with the content at full opacity
        const rest = list.originY - list.topMargin
        list.contentY = rest + 22
        compare(title.opacity, 1)
        fuzzyCompare(title.y, 44 - 22, 1)
        compare(find(page, "navBarBackground").opacity, 1)
        // s = 36: still below the show threshold
        list.contentY = rest + 36
        wait(300)
        compare(inline.opacity, 0)
        // s = 60: shown (spring)
        list.contentY = rest + 60
        wait(400)
        fuzzyCompare(inline.opacity, 1, 0.01)
        // hysteresis: 36 keeps it, 30 hides it
        list.contentY = rest + 36
        verify(page.inlineTitleShown)
        list.contentY = rest + 30
        verify(!page.inlineTitleShown)
        tryCompare(inline, "opacity", 0, 1000)

        // back to the top
        page.scrollToTop()
        compare(page.collapse, 0)
        fuzzyCompare(title.y, 44, 0.5)
    }

    // Chrome in an edge-to-edge window: the bar and the large title sit below the status bar, the
    // bar's background reaches the window top, the list starts below the header and scrolls under
    // the status bar.
    function test_navBarBelowSafeArea() {
        const host = createTemporaryObject(edgeStackComp, tc)
        const page = host.nav.currentPage
        const list = find(page, "list")
        compare(page.safeTop, 44)
        compare(page.barBottom, 44 + KitTheme.navBarHeight)
        compare(page.headerHeight, 44 + KitTheme.navBarHeight + page.largeHeaderHeight)
        tryVerify(() => list.topMargin === page.headerHeight, 1000)
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        const bar = find(page, "navBar")
        compare(bar.mapToItem(host, 0, 0).y, 44)
        compare(bar.height, KitTheme.navBarHeight)
        const title = find(page, "largeTitle")
        fuzzyCompare(title.mapToItem(host, 0, 0).y, 44 + KitTheme.navBarHeight, 0.5)
        const bg = find(page, "navBarBackground")
        compare(bg.mapToItem(host, 0, 0).y, 0)
        verify(bg.height >= 44 + KitTheme.navBarHeight, "background reaches the window top")
        // The first row is below the header, not under the status bar.
        const rowY = list.mapToItem(host, 0, -list.contentY + list.originY).y
        verify(rowY >= page.headerHeight - 1, "content starts at " + rowY)
        // Scrolled: the edge effect covers the status bar region too.
        drag(host, 200, 700, 200, 500)
        tryVerify(() => !list.moving, 4000)
        compare(page.collapse, 1)
        compare(bg.opacity, 1)
        tryCompare(find(page, "inlineTitle"), "opacity", 1, 1000)
        // The inline title is centred in the bar, below the status bar.
        const inline = find(page, "inlineTitle")
        verify(inline.mapToItem(host, 0, 0).y >= 44, "inline title at " + inline.mapToItem(host, 0, 0).y)
        // A pushed page gets the same insets.
        host.nav.push(plainPage)
        tryVerify(() => !host.nav.busy, 3000)
        const plain = host.nav.currentPage
        compare(plain.safeTop, 44)
        tryVerify(() => Math.abs(find(plain, "navBar").mapToItem(host, 0, 0).y - 44) < 0.5, 2000)
    }

    function test_scrollToTopAnimated() {
        const nav = createTemporaryObject(stackComp, tc)
        const page = nav.currentPage
        const list = find(page, "list")
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        wait(50)
        list.contentY = list.originY - list.topMargin + 500
        page.scrollToTop(true)
        wait(50)
        verify(page.scrollOffset > 10 && page.scrollOffset < 500, "animating " + page.scrollOffset)
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 1500)
    }

    function test_pullDownStretchesLargeTitle() {
        const nav = createTemporaryObject(stackComp, tc)
        const page = nav.currentPage
        const list = find(page, "list")
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        list.contentY = list.originY - list.topMargin - 80
        verify(page.scrollOffset < 0)
        const title = find(page, "largeTitle")
        fuzzyCompare(title.y, 44 + 80, 1)
        verify(title.children[0].scale > 1)
        compare(title.opacity, 1)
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
        const n = KitHaptics.eventCount
        mouseClick(find(t, "tab1"))
        compare(t.currentIndex, 1)
        compare(sel, 1)
        compare(KitHaptics.eventCount, n, "no haptic on a plain tap")
        verify(t.height >= 49 + 21)
    }

    Component {
        id: refreshPage
        Page {
            title: "Refresh"
            property int refreshes: 0
            property alias ptr: ptrItem
            InsetGroupedList {
                id: refreshList
                objectName: "list"
                anchors.fill: parent
                ListSection {
                    Repeater {
                        model: 30
                        delegate: ListRow { required property int index; title: "Row " + index }
                    }
                }
            }
            PullToRefresh {
                id: ptrItem
                flickable: refreshList
                onRefresh: { refreshes++; refreshing = true }
            }
        }
    }
    Component {
        id: refreshStack
        NavigationStack { width: 393; height: 807; initialItem: refreshPage }
    }
    function pullDown(nav, from, dist, release) {
        mousePress(nav, 200, from)
        const n = Math.ceil(dist / 10)
        for (let i = 1; i <= n; ++i)
            mouseMove(nav, 200, from + i * dist / n, 25)
        if (release !== false)
            mouseRelease(nav, 200, from + dist)
    }
    function test_refreshTriggersDuringDragAndHolds() {
        KitHaptics.reset()
        const nav = createTemporaryObject(refreshStack, tc)
        const page = nav.currentPage
        const list = find(page, "list")
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        wait(50)
        let draggingAtRefresh = false
        page.ptr.refresh.connect(() => draggingAtRefresh = list.dragging)
        pullDown(nav, 200, 200, false)
        compare(page.refreshes, 1)
        verify(draggingAtRefresh, "fired while the finger is down")
        compare(KitHaptics.lastEvent, "impact-light")
        // spinner sits in the gap above the large title
        const sp = find(page, "refreshSpinner")
        verify(sp.visible)
        const c = sp.mapToItem(page, sp.width / 2, sp.height / 2).y
        const title = find(page, "largeTitle")
        verify(c > 44 && c < title.y, "spinner " + c + " above title " + title.y)
        mouseRelease(nav, 200, 400)
        wait(800)
        fuzzyCompare(page.scrollOffset, -60, 2)
        verify(page.ptr.refreshing)
        // a second pull while refreshing does nothing
        pullDown(nav, 300, 200)
        compare(page.refreshes, 1)
        wait(800)
        fuzzyCompare(page.scrollOffset, -60, 2)
        page.ptr.refreshing = false
        wait(900)
        fuzzyCompare(page.scrollOffset, 0, 1)
        tryCompare(list, "topMargin", page.headerHeight, 1000)
    }
    function test_refreshProgressRevealsTicks() {
        const nav = createTemporaryObject(refreshStack, tc)
        const page = nav.currentPage
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        wait(50)
        pullDown(nav, 200, 110, false)
        const p = page.ptr.progress
        verify(p > 0.2 && p < 1, "progress " + p)
        compare(page.refreshes, 0)
        mouseRelease(nav, 200, 310)
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        compare(page.refreshes, 0)
    }
    function test_programmaticRefreshingHoldsOpen() {
        const nav = createTemporaryObject(refreshStack, tc)
        const page = nav.currentPage
        tryVerify(() => Math.abs(page.scrollOffset) < 1, 2000)
        wait(50)
        page.ptr.refreshing = true
        wait(800)
        fuzzyCompare(page.scrollOffset, -60, 2)
        page.ptr.refreshing = false
        wait(900)
        fuzzyCompare(page.scrollOffset, 0, 1)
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
