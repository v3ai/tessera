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
        for (const name of ["navigation", "lists", "controls", "presentation", "content", "tabs", "motion"]) {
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
        // sheet
        mouseClick(find(p, "showSheet"))
        tryVerify(() => g.sheet.presented && Math.abs(g.sheet.position - g.sheet.mediumY) < 1, 3000)
        g.sheet.dismiss()
        tryVerify(() => !g.sheet.visible, 3000)
        // action sheet
        mouseClick(find(p, "showActionSheet"))
        wait(600)
        mouseClick(find(g.actionSheet, "action0"))
        compare(g.lastAction, "Action sheet: Delete")
        compare(find(p, "lastAction").value, "Action sheet: Delete")
        // alert
        mouseClick(find(p, "showAlert"))
        wait(600)
        mouseClick(find(g.alert, "alertAction1"))
        compare(g.lastAction, "Alert: Empty")
        // context menu via long press
        const row = find(p, "menuRow")
        mousePress(row, 60, 20)
        wait(900)
        mouseRelease(row, 60, 20)
        verify(g.menu.presented)
        mouseClick(find(g.menu, "menuItem0"))
        compare(g.lastAction, "Menu: Copy")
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
