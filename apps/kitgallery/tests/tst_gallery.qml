import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Kitgallery

TestCase {
    id: tc
    name: "Gallery"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component { id: galleryComp; GalleryContent { width: 393; height: 807 } }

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
    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
    }
    function open(g, name) {
        mouseClick(find(g.stack.currentPage, "open_" + name))
        tryVerify(() => g.stack.depth === 2 && g.stack.progress === 1, 4000)
        return g.stack.currentPage
    }

    function init() { KitSettings.darkOverride = -1 }
    // Items get their geometry on the first polish pass; let it happen before touching.
    function make() {
        const g = createTemporaryObject(galleryComp, tc)
        verify(g)
        wait(200)
        return g
    }

    function test_everyPageOpensAndGoesBack() {
        const g = make()
        for (const name of ["navigation", "lists", "controls", "presentation", "content", "tabs", "motion", "biglist"]) {
            const p = open(g, name)
            verify(p.title !== "", name)
            g.stack.pop()
            tryVerify(() => g.stack.depth === 1, 3000)
        }
    }

    function test_darkSwitchRestylesTheWholeApp() {
        const g = make()
        const row = find(g.stack.currentPage, "darkRow")
        compare(KitTheme.dark, false)
        mouseClick(row, 60, 20)
        compare(KitTheme.dark, true)
        verify(find(row, "rowSwitch").checked)
        mouseClick(row, 60, 20)
        compare(KitTheme.dark, false)
    }

    function test_controlsPageControlsWork() {
        const g = make()
        const p = open(g, "controls")
        const stepper = find(p, "stepper")
        mouseClick(find(stepper, "stepperPlus"))
        compare(stepper.value, 3)
        const seg = find(p, "segmented")
        compare(seg.currentIndex, 1)
        mouseClick(find(seg, "segment3"))
        compare(seg.currentIndex, 3)
        const toggle = find(p, "toggle")
        compare(toggle.checked, true)
        mouseClick(toggle)
        compare(toggle.checked, false)
    }

    function test_presentationPageDrivesOverlays() {
        const g = make()
        const p = open(g, "presentation")
        const sheet = find(p, "sheet")
        const actionSheet = find(p, "actionSheet")
        const alert = find(p, "alert")
        const menu = find(p, "menu")
        // sheet
        mouseClick(find(p, "showSheet"))
        tryVerify(() => sheet.presented && Math.abs(sheet.position - sheet.mediumY) < 1, 3000)
        sheet.dismiss()
        tryVerify(() => !sheet.visible, 3000)
        // action sheet
        mouseClick(find(p, "showActionSheet"))
        wait(600)
        mouseClick(find(actionSheet, "action0"))
        compare(p.lastAction, "Action sheet: Delete")
        compare(find(p, "lastAction").value, "Action sheet: Delete")
        // alert
        mouseClick(find(p, "showAlert"))
        wait(600)
        mouseClick(find(alert, "alertAction1"))
        compare(p.lastAction, "Alert: Empty")
        // context menu via long press
        const row = find(p, "menuRow")
        mousePress(row, 60, 20)
        wait(900)
        mouseRelease(row, 60, 20)
        verify(menu.presented)
        mouseClick(find(menu, "menuItem0"))
        compare(p.lastAction, "Menu: Copy")
    }

    function test_bigListScrollsAndRoundsSectionEnds() {
        const g = make()
        const p = open(g, "biglist")
        const list = find(p, "bigList")
        compare(list.count, 1000)
        function cells() {
            const out = []
            for (let i = 0; i < list.contentItem.children.length; ++i) {
                const c = list.contentItem.children[i]
                if (c.objectName === "groupedCell")
                    out.push(c)
            }
            return out
        }
        // Far fewer cells than rows exist: the list is virtualized.
        tryVerify(() => cells().length > 5 && cells().length < 60, 3000)
        // Section A has 40 rows; scroll until its last row is on screen.
        list.positionViewAtIndex(39, ListView.Center)
        wait(100)
        const byIndex = (i) => cells().find(c => c.index === i)
        const last = byIndex(39)
        const next = byIndex(40)
        verify(last && next)
        verify(last.isLast && !last.isFirst)
        verify(next.isFirst && !next.isLast)
        compare(find(last, "cellCard").bottomLeftRadius, last.radius)
        compare(find(last, "cellCard").topLeftRadius, 0)
        compare(find(next, "cellCard").topLeftRadius, next.radius)
        verify(last.rowItem.isLast)
        verify(!byIndex(38).isLast)
        // Jump deep into the list and make sure rows are still created.
        list.positionViewAtIndex(900, ListView.Beginning)
        tryVerify(() => cells().some(c => c.index === 900), 3000)
    }

    function test_listsPageSwipeAndRefresh() {
        const g = make()
        const p = open(g, "lists")
        const swipe = find(p, "swipeFirst")
        swipe.open()
        tryVerify(() => swipe.opened && Math.abs(swipe.revealed - swipe.maxReveal) < 1, 3000)
        mouseClick(find(swipe, "swipeAction_delete"))
        compare(find(p, "swipedAction").value, "delete")

        const list = find(p, "list")
        compare(find(p, "refreshCount").value, "0")
        tryVerify(() => Math.abs(p.scrollOffset) < 1, 2000)
        mousePress(p, 200, 150)
        for (let i = 1; i <= 12; ++i)
            mouseMove(p, 200, 150 + i * 22, 12)
        mouseRelease(p, 200, 414)
        tryCompare(find(p, "refreshCount"), "value", "1", 4000)
        verify(list !== null)
    }

    function test_navigationPageCollapsesAndPushes() {
        const g = make()
        const p = open(g, "navigation")
        tryVerify(() => Math.abs(p.scrollOffset) < 1, 2000)
        drag(p, 200, 600, 200, 380)
        tryVerify(() => !find(p, "list").moving, 4000)
        compare(p.collapse, 1)
        p.scrollToTop()
        mouseClick(find(p, "pushInline"))
        tryVerify(() => g.stack.depth === 3 && g.stack.progress === 1, 4000)
        compare(g.stack.currentPage.title, "Details")
        drag(g.stack, 4, 400, 300, 400)
        tryVerify(() => g.stack.depth === 2, 4000)
    }

    function test_tabsPageSwitchesTab() {
        const g = make()
        const p = open(g, "tabs")
        const tabs = find(p, "tabs")
        mouseClick(find(tabs, "tab2"))
        compare(tabs.currentIndex, 2)
    }

    function test_motionPageMovesBall() {
        const g = make()
        const p = open(g, "motion")
        const track = find(p, "track")
        const ball = find(p, "ball")
        mouseClick(track, 250, 60)
        tryVerify(() => Math.abs(ball.x - (250 - 22)) < 2, 4000)
    }
}
