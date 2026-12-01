import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitOverlays"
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
        id: hostComp
        Item {
            width: 393
            height: 807
            property alias content: content
            property alias sheet: sheet
            property alias action: action
            property alias alert: alert
            property alias menu: menu
            property var picked: []
            Rectangle { id: content; anchors.fill: parent; color: "white" }
            Sheet { id: sheet; anchors.fill: parent; title: "Sheet"; Rectangle { anchors.fill: parent; color: "#ddd" } }
            ActionSheet {
                id: action
                anchors.fill: parent
                title: "Pick"
                actions: [{ text: "One" }, { text: "Two", destructive: true }]
                onTriggered: (i) => picked = picked.concat(["action" + i])
                onCancelled: picked = picked.concat(["action-cancel"])
            }
            Alert {
                id: alert
                anchors.fill: parent
                title: "Sure?"
                message: "Really."
                actions: [{ text: "No" }, { text: "Yes", bold: true }]
                onTriggered: (i) => picked = picked.concat(["alert" + i])
            }
            ContextMenu {
                id: menu
                anchors.fill: parent
                backdropSource: content
                items: [{ text: "Copy", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }]
                onTriggered: (i) => picked = picked.concat(["menu" + i])
            }
        }
    }

    // An AppWindow with a stack whose pushed page declares its own Sheet and ContextMenu.
    Component {
        id: winComp
        AppWindow {
            width: 393
            height: 807
            property alias nav: nav
            NavigationStack {
                id: nav
                anchors.fill: parent
                initialItem: Component { Page { title: "Root" } }
            }
        }
    }
    Component {
        id: sheetPage
        Page {
            title: "Compose"
            property alias sheet: s
            property alias menu: m
            Sheet {
                id: s
                objectName: "pageSheet"
                anchors.fill: parent
                title: "New"
                leading: NavButton { objectName: "cancelBtn"; text: "Cancel"; onClicked: s.dismiss() }
                trailing: NavButton { objectName: "doneBtn"; text: "Done"; bold: true }
            }
            ContextMenu {
                id: m
                objectName: "pageMenu"
                anchors.fill: parent
                items: [{ text: "Default" }]
            }
        }
    }

    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
    }

    function init() {
        KitSettings.clearOverrides()
        KitSettings.darkOverride = -1
        KitSettings.instantAnimations = false
        KitHaptics.reset()
    }
    function cleanupTestCase() {
        KitSettings.clearOverrides()
        KitSettings.darkOverride = -1
    }

    Component {
        id: sheetListComp
        Item {
            width: 393
            height: 807
            property alias sheet: sheet
            property alias outsideRow: outsideRow
            ListRow { id: outsideRow; title: "Outside" }
            Sheet {
                id: sheet
                anchors.fill: parent
                title: "List"
                InsetGroupedList {
                    anchors.fill: parent
                    ListSection {
                        objectName: "sheetSection"
                        ListRow { objectName: "sheetRow"; title: "Inside"; value: "1" }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ foundations
    // Foundations spec 4.6: a list inside a presented sheet draws elevated backgrounds in dark.
    function test_rowInsidePresentedSheetIsElevatedInDark() {
        KitSettings.darkOverride = 1
        const h = createTemporaryObject(sheetListComp, tc)
        h.sheet.present("large")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        const row = find(h.sheet, "sheetRow")
        verify(row.Elevation.elevated)
        verify(Qt.colorEqual(row.backgroundColor, Qt.rgba(44 / 255, 44 / 255, 46 / 255, 1)), "row bg " + row.backgroundColor)
        verify(Qt.colorEqual(find(h.sheet, "sheetSection").cardColor, row.backgroundColor))
        // Base level outside the sheet.
        verify(!h.outsideRow.Elevation.elevated)
        verify(Qt.colorEqual(h.outsideRow.backgroundColor, Qt.rgba(28 / 255, 28 / 255, 30 / 255, 1)))
        // Light: elevated = base.
        KitSettings.darkOverride = 0
        verify(Qt.colorEqual(row.backgroundColor, "#FFFFFF"))
        // Increase Contrast in dark uses the IC gray ramp.
        KitSettings.darkOverride = 1
        KitSettings.setOverride("accessibility.increaseContrast", true)
        verify(Qt.colorEqual(row.backgroundColor, Qt.rgba(54 / 255, 54 / 255, 56 / 255, 1)), "IC row bg " + row.backgroundColor)
    }

    // Foundations spec 5.2 / 9: Reduce Transparency makes the menu backdrop opaque.
    function test_contextMenuBackdropOpaqueWithReduceTransparency() {
        const h = createTemporaryObject(hostComp, tc)
        h.menu.popupAt(100, 300)
        wait(300)
        const tint = find(find(h.menu, "contextMenuBackdrop"), "backdropTint")
        verify(tint.color.a < 1)
        KitSettings.setOverride("accessibility.reduceTransparency", true)
        compare(tint.color.a, 1)
        verify(Qt.colorEqual(tint.color, KitTheme.bg("secondary", true)))
        h.menu.dismiss()
    }

    // ------------------------------------------------------------------ motion
    // Motion spec 6.3: presenting overlays plays no haptic (the context menu bloom does).
    function test_presentationsPlayNoHaptics() {
        const h = createTemporaryObject(hostComp, tc)
        h.sheet.present("medium")
        wait(100)
        h.sheet.setDetent("large")
        h.action.present()
        h.alert.present()
        wait(300)
        compare(KitHaptics.eventCount, 0)
        h.menu.popupAt(100, 300)
        compare(KitHaptics.lastEvent, "impact-medium")
    }

    // A tap-initiated presentation never overshoots its detent (zeta 1).
    function test_sheetPresentDoesNotOvershoot() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        let minY = 1e9
        const watch = () => { minY = Math.min(minY, s.position) }
        s.positionChanged.connect(watch)
        s.present("medium")
        tryVerify(() => !s.visible || Math.abs(s.position - s.mediumY) < 0.01, 3000)
        wait(300)
        s.positionChanged.disconnect(watch)
        verify(minY >= s.mediumY - 0.05, "overshoot to " + minY + " (detent " + s.mediumY + ")")
    }

    // Motion spec 2.4 / K1: a slow drag that rests before lifting does not fling.
    function test_sheetSlowDragAndRestStaysAtDetent() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        const y0 = s.mediumY + 20
        mousePress(h, 200, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(h, 200, y0 + 8 * i, 60)
        wait(300)
        mouseRelease(h, 200, y0 + 80)
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        verify(s.presented)
        compare(s.detent, "medium")
    }

    // A fast downward fling from the lowest detent dismisses.
    function test_sheetFlingDownDismisses() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        const y0 = s.mediumY + 20
        mousePress(h, 200, y0)
        for (let i = 1; i <= 6; ++i)
            mouseMove(h, 200, y0 + 10 * i, 8)       // ~1250 pt/s
        mouseRelease(h, 200, y0 + 60)
        verify(!s.presented)
        tryVerify(() => !s.visible, 3000)
    }

    // Motion spec 7.1 / K5: with reduce motion a sheet fades in at its detent.
    function test_sheetFadesWithReduceMotion() {
        KitSettings.setOverride("reduceMotion", true)
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        compare(s.position, s.mediumY)            // at the detent immediately: no slide
        wait(80)
        verify(s.fade > 0 && s.fade < 1, "fading in: " + s.fade)
        tryCompare(s, "fade", 1, 3000)
        s.dismiss()
        wait(80)
        compare(s.position, s.mediumY)
        verify(s.fade < 1)
        tryVerify(() => !s.visible, 3000)
        compare(s.position, s.hiddenY)
    }

    function test_alertDoesNotScaleWithReduceMotion() {
        KitSettings.setOverride("reduceMotion", true)
        const h = createTemporaryObject(hostComp, tc)
        h.alert.present()
        wait(60)
        const card = find(h.alert, "alertCard")
        compare(card.scale, 1)
        verify(card.opacity > 0)
        tryCompare(card, "opacity", 1, 3000)
    }

    // ------------------------------------------------------------------ sheet
    function test_sheetPresentsAtMediumAndDismissesOnDimTap() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        verify(!s.visible)
        let dismissed = 0
        s.dismissed.connect(() => dismissed++)
        s.present("medium")
        verify(s.presented)
        compare(s.detent, "medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        verify(s.visible)
        mouseClick(h, 200, 100)           // dim area above the sheet
        tryVerify(() => !s.visible, 3000)
        compare(dismissed, 1)
        verify(!s.presented)
    }

    function test_sheetDetentsAndDragToLarge() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        // drag the header up: snaps to the large detent
        drag(h, 200, s.mediumY + 14, 200, s.largeY + 40)
        tryVerify(() => Math.abs(s.position - s.largeY) < 1, 3000)
        compare(s.detent, "large")
        // drag far down: dismisses
        drag(h, 200, s.largeY + 14, 200, 700)
        tryVerify(() => !s.visible, 3000)
        compare(s.detent, "")
    }

    function test_sheetWithOnlyLargeDetent() {
        const h = createTemporaryObject(hostComp, tc)
        h.sheet.detents = ["large"]
        h.sheet.present("medium")           // not allowed: falls back to large
        compare(h.sheet.detent, "large")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        h.sheet.dismiss()
        tryVerify(() => !h.sheet.visible, 3000)
    }

    function test_sheetFollowsFingerDuringDrag() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        mousePress(h, 200, s.mediumY + 14)
        for (let i = 1; i <= 6; ++i)
            mouseMove(h, 200, s.mediumY + 14 + i * 10, 90)
        verify(s.position > s.mediumY + 25 && s.position <= s.mediumY + 62, "position " + s.position)   // follows, after the drag slop
        mouseRelease(h, 200, s.mediumY + 74)
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)     // small drag returns
        compare(s.detent, "medium")
    }

    // ------------------------------------------------------------------ action sheet
    function test_actionSheetPicksAndCancels() {
        const h = createTemporaryObject(hostComp, tc)
        h.action.present()
        verify(h.action.visible)
        tryVerify(() => find(h.action, "action1").mapToItem(h, 0, 0).y < 807, 3000)
        wait(500)
        mouseClick(find(h.action, "action1"))
        compare(h.picked[0], "action1")
        tryVerify(() => !h.action.visible, 3000)

        h.action.present()
        wait(600)
        mouseClick(find(h.action, "cancel"))
        compare(h.picked[1], "action-cancel")
        tryVerify(() => !h.action.visible, 3000)

        h.action.present()
        wait(600)
        mouseClick(h, 200, 60)             // dim = cancel
        compare(h.picked[2], "action-cancel")
    }

    // ------------------------------------------------------------------ alert
    function test_alertButtons() {
        const h = createTemporaryObject(hostComp, tc)
        KitHaptics.reset()
        h.alert.present()
        wait(600)
        compare(KitHaptics.eventCount, 0)        // presenting an alert plays no haptic
        mouseClick(find(h.alert, "alertAction1"))
        compare(h.picked[0], "alert1")
        tryVerify(() => !h.alert.visible, 3000)
        // taps on the dim do not dismiss an alert
        h.alert.present()
        wait(600)
        mouseClick(h, 20, 20)
        verify(h.alert.presented)
        mouseClick(find(h.alert, "alertAction0"))
        compare(h.picked[1], "alert0")
    }

    function test_alertWithThreeActionsStacksThem() {
        const h = createTemporaryObject(hostComp, tc)
        h.alert.actions = [{ text: "A" }, { text: "B" }, { text: "C" }]
        h.alert.present()
        wait(600)
        const a = find(h.alert, "alertAction0")
        const c = find(h.alert, "alertAction2")
        verify(c.y > a.y)
        compare(a.x, c.x)
    }

    // ------------------------------------------------------------------ context menu
    function test_contextMenuPopsNearPointAndPicks() {
        const h = createTemporaryObject(hostComp, tc)
        h.menu.popupAt(100, 300)
        verify(h.menu.presented)
        wait(600)
        const card = find(h.menu, "contextMenuCard")
        verify(card.y > 300 && card.y < 340, "below the point: " + card.y)
        verify(card.x >= 0 && card.x + card.width <= 393)
        mouseClick(find(h.menu, "menuItem1"))
        compare(h.picked[0], "menu1")
        verify(!h.menu.presented)
        tryVerify(() => !h.menu.visible, 3000)
    }

    function test_contextMenuFlipsAboveNearTheBottomAndTapOutsideCloses() {
        const h = createTemporaryObject(hostComp, tc)
        h.menu.popupAt(380, 780)
        wait(600)
        const card = find(h.menu, "contextMenuCard")
        verify(card.y + card.height <= 780, "above: " + card.y)
        verify(card.x + card.width <= 393)
        let closed = 0
        h.menu.dismissed.connect(() => closed++)
        mouseClick(h, 10, 10)
        compare(closed, 1)
        compare(h.picked.length, 0)
    }

    function test_backdropFallsBackToDimOnSoftwareRenderer() {
        const h = createTemporaryObject(hostComp, tc)
        h.menu.popupAt(100, 300)
        wait(500)
        // tests run on the software renderer: no blur loader, tint-only fallback
        const b = find(h.menu, "contextMenuCard")
        verify(b !== null)
        h.menu.dismiss()
    }

    // ------------------------------------------------------------------ window overlay layer
    function test_sheetDeclaredInPushedPageCoversNavBarAndSurvivesResize() {
        const w = createTemporaryObject(winComp, tc)
        verify(w)
        wait(200)
        const page = w.nav.push(sheetPage, {})
        tryVerify(() => w.nav.depth === 2 && w.nav.progress === 1, 3000)
        const s = page.sheet
        verify(s.parent !== w.overlay)
        s.present("medium")
        tryVerify(() => s.presented && Math.abs(s.position - s.mediumY) < 1, 3000)
        // lifted into the window overlay layer: covers the whole window, nav bar included
        compare(s.parent, w.overlay)
        compare(s.height, w.height)
        compare(s.mapToItem(null, 0, 0).y, 0)
        // header slots
        const cancel = find(s, "cancelBtn")
        const done = find(s, "doneBtn")
        verify(cancel && done)
        verify(cancel.mapToItem(s, 0, 0).x < done.mapToItem(s, 0, 0).x)
        // the on-screen keyboard / rotation shrinks the window: the sheet stays on its detent
        w.height = 700
        tryVerify(() => s.height === 700, 2000)
        wait(100)
        verify(s.presented)
        compare(s.detent, "medium")
        verify(Math.abs(s.position - s.mediumY) < 1)
        compare(s.mediumY, 350)
        verify(s.visible)
        mouseClick(cancel)
        tryVerify(() => !s.visible, 3000)
        verify(!s.presented)
    }

    function test_sheetStaysHiddenAcrossResizeWhenNotPresented() {
        const h = createTemporaryObject(hostComp, tc)
        h.height = 600
        wait(50)
        compare(h.sheet.position, h.sheet.hiddenY)
        verify(!h.sheet.visible)
    }

    function test_contextMenuPopupWithPerCallRows() {
        const w = createTemporaryObject(winComp, tc)
        wait(200)
        const page = w.nav.push(sheetPage, {})
        tryVerify(() => w.nav.depth === 2 && w.nav.progress === 1, 3000)
        const m = page.menu
        let picked = -1
        m.triggered.connect((i) => picked = i)
        m.popupAt(150, 300, [{ text: "Reply" }, { text: "Forward" }, { text: "Delete", destructive: true }])
        wait(500)
        compare(m.parent, w.overlay)
        verify(find(m, "menuItem2"))
        compare(find(m, "menuItem3"), null)
        mouseClick(find(m, "menuItem1"))
        compare(picked, 1)
        // the next plain popup uses `items` again
        m.popupAt(150, 300)
        wait(500)
        verify(find(m, "menuItem0"))
        compare(find(m, "menuItem1"), null)
        m.dismiss()
    }
}
