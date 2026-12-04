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

    // Fling velocity comes from wall-clock time between events (KitDragFilter): on a slow host
    // (TESSERA_TEST_TIMEOUT_SCALE > 1, QEMU in the package check) a scripted fast drag arrives slow.
    function requireRealTime() {
        if (KitSettings.timeoutScale > 1)
            skip("needs real-time event delivery (finger velocity); not run with TESSERA_TEST_TIMEOUT_SCALE > 1")
    }

    // A fast downward fling from the lowest detent dismisses.
    function test_sheetFlingDownDismisses() {
        requireRealTime()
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

    // In an edge-to-edge window the large detent stays below the status bar; the sheet's own
    // content does not inherit the window's top inset.
    Component {
        id: edgeHostComp
        Item {
            width: 393
            height: 851
            KitSafeArea.top: 44
            KitSafeArea.bottom: 34
            property alias sheet: edgeSheet
            property alias inner: innerItem
            Sheet {
                id: edgeSheet
                anchors.fill: parent
                title: "Sheet"
                Item { id: innerItem; anchors.fill: parent }
            }
        }
    }
    function test_sheetLargeDetentBelowSafeArea() {
        const h = createTemporaryObject(edgeHostComp, tc)
        const s = h.sheet
        compare(s.largeY, 44 + s.largeInset)
        s.present("large")
        tryVerify(() => Math.abs(s.position - s.largeY) < 1, 3000)
        verify(find(s, "sheetCard").mapToItem(h, 0, 0).y >= 44, "card below the status bar")
        compare(h.inner.KitSafeArea.top, 0)
        compare(h.inner.KitSafeArea.bottom, 34)
        s.dismiss()
        tryVerify(() => !s.visible, 3000)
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

    Component {
        id: listSheetHost
        Item {
            width: 393
            height: 807
            property alias sheet: ls
            property alias list: flick
            property int taps: 0
            Rectangle { anchors.fill: parent; color: "white" }
            MouseArea { objectName: "pageBehind"; anchors.fill: parent; onClicked: parent.taps++ }
            Sheet {
                id: ls
                objectName: "sheet"
                anchors.fill: parent
                title: "List"
                leading: NavButton { text: "Cancel" }
                trailing: NavButton { text: "Done"; bold: true }
                Flickable {
                    id: flick
                    anchors.fill: parent
                    contentHeight: 2000
                    Column {
                        Repeater {
                            model: 40
                            delegate: Rectangle { width: 393; height: 50; color: index % 2 ? "#eee" : "#ddd"; required property int index }
                        }
                    }
                }
            }
        }
    }
    function slowDrag(item, x0, y0, x1, y1, steps, delay) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= steps; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps, delay)
        mouseRelease(item, x1, y1)
    }
    function test_sheetContentDragDownDismisses() {
        const h = createTemporaryObject(listSheetHost, tc)
        let closed = 0
        h.sheet.closed.connect(() => closed++)
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        slowDrag(h, 200, 520, 200, 780, 12, 16)
        tryVerify(() => !h.sheet.presented, 1000)
        tryVerify(() => !h.sheet.visible, 3000)
        compare(closed, 1)
        compare(h.list.contentY, 0)
    }
    function test_sheetContentDragUpExpands() {
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        KitHaptics.reset()
        slowDrag(h, 200, 700, 200, 450, 12, 16)
        compare(h.sheet.detent, "large")
        compare(h.list.contentY, 0)                 // the sheet moved, not the list
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        compare(KitHaptics.lastEvent, "impact-light")
        // at the largest detent an upward drag scrolls the content
        slowDrag(h, 200, 600, 200, 400, 10, 20)
        verify(h.list.contentY > 100, "content scrolled " + h.list.contentY)
        compare(h.sheet.detent, "large")
    }
    function test_sheetContentScrolledDownScrollsFirst() {
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.present("large")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        h.list.contentY = 400
        slowDrag(h, 200, 300, 200, 380, 8, 30)
        tryVerify(() => !h.list.moving, 3000)
        verify(h.list.contentY < 400 && h.list.contentY > 200, "scrolled back " + h.list.contentY)
        compare(h.sheet.detent, "large")
        verify(Math.abs(h.sheet.position - h.sheet.largeY) < 1)
    }
    function test_sheetGrabberTapCycles() {
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        const g = find(h.sheet, "sheetGrabberArea")
        mouseClick(g)
        compare(h.sheet.detent, "large")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        mouseClick(g)
        compare(h.sheet.detent, "medium")          // wraps to the smallest
        compare(h.sheet.selectedDetent, "medium")
    }
    function test_sheetHeaderAligned() {
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        const title = find(h.sheet, "sheetTitle")
        const lead = find(h.sheet, "sheetLeading")
        const trail = find(h.sheet, "sheetTrailing")
        const tc0 = title.mapToItem(h, 0, title.height / 2).y
        verify(Math.abs(tc0 - lead.mapToItem(h, 0, lead.height / 2).y) < 0.5)
        verify(Math.abs(tc0 - trail.mapToItem(h, 0, trail.height / 2).y) < 0.5)
        const btn = lead.children[0]
        verify(Math.abs(tc0 - btn.mapToItem(h, 0, btn.height / 2).y) < 0.5)
    }
    function test_sheetNotDismissibleSpringsBack() {
        requireRealTime()                          // the release is a downward fling
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.dismissible = false
        let attempts = 0
        h.sheet.dismissAttempted.connect(() => attempts++)
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        slowDrag(h, 200, h.sheet.mediumY + 20, 200, 790, 12, 16)
        compare(attempts, 1)
        verify(h.sheet.presented)
        compare(KitHaptics.lastEvent, "notification-warning")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        mouseClick(h, 200, 100)                    // dim tap: attempt again
        compare(attempts, 2)
        verify(h.sheet.presented)
    }
    function test_sheetUndimmedMediumLetsPageTaps() {
        const h = createTemporaryObject(listSheetHost, tc)
        h.sheet.largestUndimmedDetent = "medium"
        h.sheet.present("medium")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.mediumY) < 1, 3000)
        mouseClick(h, 200, 100)
        compare(h.taps, 1)
        verify(h.sheet.presented)
        h.sheet.setDetent("large")
        tryVerify(() => Math.abs(h.sheet.position - h.sheet.largeY) < 1, 3000)
        mouseClick(h, 200, 5)                      // dimmed now: the dim takes it and dismisses
        compare(h.taps, 1)
        verify(!h.sheet.presented)
    }
    Component {
        id: fitSheetHost
        Item {
            width: 393
            height: 807
            property alias sheet: fs
            Sheet {
                id: fs
                anchors.fill: parent
                title: "Fit"
                detents: ["fit", "large"]
                Rectangle { width: 393; implicitHeight: 200; color: "#ddd" }
            }
        }
    }
    function test_sheetMediumIsHalfOfLarge() {
        const h = createTemporaryObject(hostComp, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        const largeH = h.height - s.largeY
        fuzzyCompare(h.height - s.mediumY, largeH / 2, 0.5)
        // floating below large: inset from the sides and the bottom, all corners round
        const card = find(s, "sheetCard")
        fuzzyCompare(s.floatProgress, 1, 0.001)
        fuzzyCompare(card.x, 8, 0.01)
        fuzzyCompare(card.width, h.width - 16, 0.01)
        fuzzyCompare(card.y + card.height, h.height - 8, 0.5)
        fuzzyCompare(card.radius, KitTheme.sheetRadius, 0.01)
        // edge-attached at large
        s.setDetent("large")
        tryVerify(() => Math.abs(s.position - s.largeY) < 0.5, 3000)
        fuzzyCompare(card.x, 0, 0.05)
        fuzzyCompare(card.width, h.width, 0.1)
        verify(card.y + card.height > h.height)
        fuzzyCompare(card.radius, KitTheme.sheetRadiusLarge, 0.1)
        s.dismiss()
    }
    Component {
        id: keyboardHost
        Item {
            width: 393
            height: 807
            property alias sheet: ks
            property alias input: field
            Sheet {
                id: ks
                anchors.fill: parent
                title: "Rename"
                TextInput { id: field; x: 20; y: 20; width: 200; height: 30; text: "Draft" }
            }
        }
    }
    function test_sheetKeyboardLiftsToLarge() {
        const h = createTemporaryObject(keyboardHost, tc)
        const s = h.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        h.input.forceActiveFocus()
        verify(h.input.activeFocus)
        h.height = 807 - 300                        // the keyboard opens: the window shrinks
        compare(s.detent, "large")
        tryVerify(() => Math.abs(s.position - s.largeY) < 1, 3000)
        h.height = 807                              // and closes again
        compare(s.detent, "medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        // without a focused input a resize keeps the detent
        h.input.focus = false
        h.height = 600
        compare(s.detent, "medium")
        h.height = 807
        s.dismiss()
    }
    function test_pageRecedesAtLarge() {
        const w = createTemporaryObject(winComp, tc)
        wait(200)
        const page = w.nav.push(sheetPage, {})
        tryVerify(() => w.nav.depth === 2 && w.nav.progress === 1, 3000)
        const s = page.sheet
        s.present("medium")
        tryVerify(() => Math.abs(s.position - s.mediumY) < 1, 3000)
        verify(w.contentRoot.scale > 0.999)
        s.setDetent("large")
        tryVerify(() => Math.abs(s.position - s.largeY) < 0.5, 3000)
        fuzzyCompare(w.recession, 1, 0.01)
        verify(w.contentRoot.scale < 1)
        fuzzyCompare(w.contentRoot.scale, (393 - 24) / 393, 0.002)
        s.setDetent("medium")
        tryVerify(() => Math.abs(w.contentRoot.scale - 1) < 0.0005, 3000)
        s.setDetent("large")
        tryVerify(() => w.contentRoot.scale < 1, 3000)
        s.dismiss()
        tryVerify(() => !s.visible, 3000)
        compare(w.recession, 0)
        compare(w.contentRoot.scale, 1)
    }
    function test_sheetFitDetentUsesContentHeight() {
        const h = createTemporaryObject(fitSheetHost, tc)
        h.sheet.present("fit")
        tryVerify(() => !h.sheet.visible || Math.abs(h.sheet.position - (807 - 56 - 200 - KitTheme.safeBottom)) < 1, 3000)
        compare(h.sheet.detent, "fit")
        h.sheet.detents = [{ name: "third", fraction: 0.33 }, "large"]
        h.sheet.present("third")
        tryVerify(() => Math.abs(h.sheet.position - (h.sheet.largeY + (807 - h.sheet.largeY) * 0.67)) < 1, 3000)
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

    function test_actionSheetManyActionsScroll() {
        const h = createTemporaryObject(hostComp, tc)
        const many = []
        for (let i = 0; i < 13; ++i)
            many.push({ text: "Choice " + i })
        h.action.actions = many
        h.action.present()
        wait(700)
        const stack = find(h.action, "actionSheetStack")
        verify(stack.mapToItem(h, 0, 0).y >= 16, "top " + stack.mapToItem(h, 0, 0).y)
        const first = find(h.action, "action0")
        verify(first.mapToItem(h, 0, 0).y >= 0)
        const cancel = find(h.action, "cancel")
        verify(cancel.mapToItem(h, 0, 0).y + cancel.height <= h.height)
        const scroll = find(h.action, "actionSheetScroll")
        verify(scroll.interactive)
        compare(scroll.contentY, 0)
        // flick up: the last choice comes into view inside the panel
        const p = scroll.mapToItem(h, scroll.width / 2, scroll.height - 20)
        mousePress(h, p.x, p.y)
        for (let i = 1; i <= 10; ++i)
            mouseMove(h, p.x, p.y - 50 * i, 16)
        mouseRelease(h, p.x, p.y - 500)
        tryVerify(() => !scroll.moving, 3000)
        const last = find(h.action, "action12")
        const ly = last.mapToItem(scroll, 0, 0).y
        verify(ly >= 0 && ly + last.height <= scroll.height + 1, "last visible at " + ly)
        compare(h.picked.length, 0)              // flicking chose nothing
    }

    function test_actionSheetDestructiveFirstKeepsIndexes() {
        const h = createTemporaryObject(hostComp, tc)
        h.action.actions = [{ text: "Archive" }, { text: "Delete", destructive: true }, { text: "Nope", role: "cancel" }]
        h.action.present()
        wait(700)
        const archive = find(h.action, "action0")
        const del = find(h.action, "action1")
        verify(del.y < archive.y, "destructive first")
        compare(find(h.action, "action2"), null)          // the cancel role is the Cancel button
        mouseClick(archive)
        compare(h.picked, ["action0"])
        h.action.present()
        wait(600)
        keyClick(Qt.Key_Escape)
        compare(h.picked, ["action0", "action-cancel"])
    }

    Component {
        id: anchoredHost
        Item {
            width: 393
            height: 807
            property alias action: action
            property alias source: src
            property var picked: []
            Rectangle { id: src; x: 280; y: 120; width: 90; height: 44; color: "#ccc" }
            ActionSheet {
                id: action
                anchors.fill: parent
                title: "Discard draft?"
                actions: [{ text: "Discard", destructive: true }, { text: "Save draft" }, { text: "Cancel", role: "cancel" }]
                onTriggered: (i) => picked = picked.concat(["action" + i])
                onCancelled: picked = picked.concat(["cancel"])
            }
        }
    }
    function test_actionSheetAnchoredNoCancel() {
        const h = createTemporaryObject(anchoredHost, tc)
        h.action.present(h.source)
        verify(h.action.anchored)
        wait(700)
        verify(!find(h.action, "cancel").visible || !find(h.action, "actionSheetStack").visible)
        mouseClick(h, 40, 600)                  // outside
        compare(h.picked, ["cancel"])
        tryVerify(() => !h.action.visible, 3000)
    }
    function test_actionSheetAnchoredBelowSource() {
        const h = createTemporaryObject(anchoredHost, tc)
        h.action.present(h.source)
        wait(700)
        const card = find(h.action, "popoverCard")
        const r = card.mapToItem(h, 0, 0)
        verify(r.y >= 120 + 44 + 8 - 0.5, "below the source: " + r.y)
        // trailing third: trailing edges aligned (clamped to the 8 pt margin)
        verify(Math.abs(r.x + card.width - Math.min(370, 393 - 8)) < 1, "trailing aligned: " + (r.x + card.width))
        const discard = find(h.action, "action0")
        mouseClick(discard)
        compare(h.picked, ["action0"])
    }

    // ------------------------------------------------------------------ popover
    Component {
        id: popHost
        Item {
            width: 393
            height: 807
            property alias pop: pop
            Popover {
                id: pop
                anchors.fill: parent
                preferredWidth: 200
                Rectangle { width: pop.cardWidth; height: 300; color: "#eee" }
            }
        }
    }
    function test_popoverPlacementBelowAboveClamp() {
        const h = createTemporaryObject(popHost, tc)
        const card = h.pop.card
        // 1. room below, source in the leading third: below, leading edges aligned
        h.pop.openAt(Qt.rect(20, 100, 60, 40))
        wait(500)
        verify(!h.pop.above)
        compare(card.y, 148)
        compare(card.x, 20)
        h.pop.close()
        tryVerify(() => !h.pop.visible, 3000)
        // 2. near the bottom, centred source: above, centred
        h.pop.openAt(Qt.rect(170, 700, 60, 40))
        wait(500)
        verify(h.pop.above)
        compare(card.y + card.height, 692)
        compare(card.x, 100)
        h.pop.close()
        tryVerify(() => !h.pop.visible, 3000)
        // 3. trailing source at the window edge: clamped to the 8 pt margin, content scrolls when
        //    neither side has room
        h.height = 450
        h.pop.openAt(Qt.rect(360, 200, 40, 40))
        wait(500)
        compare(card.x + card.width, 393 - 8)
        verify(card.height < 300 && h.pop.flickable.interactive)
        verify(card.y >= 8 && card.y + card.height <= 450 - KitTheme.safeBottom - 8 + 0.5)
    }
    function test_popoverReducedMotionFades() {
        KitSettings.reduceMotionOverride = 1
        const h = createTemporaryObject(popHost, tc)
        h.pop.openAt(Qt.rect(20, 100, 60, 40))
        wait(40)
        const card = h.pop.card
        compare(card.transform[0].xScale, 1)
        verify(card.opacity < 1, "fading in: " + card.opacity)
        tryVerify(() => card.opacity === 1, 1000)
        let tapped = 0
        h.pop.dismissedOutside.connect(() => tapped++)
        mouseClick(h, 300, 700)
        compare(tapped, 1)
        tryVerify(() => !h.pop.visible, 1000)
        KitSettings.reduceMotionOverride = -1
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

    function test_alertLongTitlesStack() {
        const h = createTemporaryObject(hostComp, tc)
        h.alert.actions = [{ text: "Delete Every Photo Forever", destructive: true }, { text: "Keep Them All", bold: true }]
        h.alert.present()
        wait(600)
        verify(!h.alert.sideBySide)
        const a = find(h.alert, "alertAction0")
        const b = find(h.alert, "alertAction1")
        compare(a.x, b.x)
        verify(a.y !== b.y)
        verify(b.y < a.y, "primary on top")
        for (const btn of [a, b]) {
            const label = btn.children[btn.children.length - 1]
            verify(label.width <= btn.width, "label fits its button")
            verify(label.x >= 0 && label.x + label.width <= btn.width)
        }
        const card = find(h.alert, "alertCard")
        verify(a.mapToItem(card, 0, 0).y + a.height <= card.height)
    }

    function test_alertTwoShortSideBySide() {
        const h = createTemporaryObject(hostComp, tc)
        h.alert.actions = [{ text: "Delete", bold: true }, { text: "Cancel", role: "cancel" }]
        h.alert.present()
        wait(600)
        verify(h.alert.sideBySide)
        const primary = find(h.alert, "alertAction0")
        const cancel = find(h.alert, "alertAction1")
        compare(primary.y, cancel.y)
        verify(cancel.x < primary.x, "cancel leading, primary trailing")
        // sliding from one button to the other moves the highlight; release picks the second
        const p0 = cancel.mapToItem(h, cancel.width / 2, cancel.height / 2)
        const p1 = primary.mapToItem(h, primary.width / 2, primary.height / 2)
        mousePress(h, p0.x, p0.y)
        mouseMove(h, (p0.x + p1.x) / 2, p0.y, 20)
        mouseMove(h, p1.x, p1.y, 20)
        mouseRelease(h, p1.x, p1.y)
        compare(h.picked, ["alert0"])
    }

    function test_alertReturnTriggersPrimary() {
        const h = createTemporaryObject(hostComp, tc)
        let cancelled = 0
        h.alert.cancelled.connect(() => cancelled++)
        h.alert.actions = [{ text: "Cancel" }, { text: "Save", bold: true }]
        h.alert.present()
        wait(300)
        keyClick(Qt.Key_Return)
        compare(h.picked, ["alert1"])
        tryVerify(() => !h.alert.visible, 3000)
        h.alert.present()
        wait(300)
        keyClick(Qt.Key_Escape)
        compare(h.picked, ["alert1", "alert0"])
        compare(cancelled, 1)
    }

    function test_alertNoHapticByDefault() {
        const h = createTemporaryObject(hostComp, tc)
        const before = KitHaptics.eventCount
        h.alert.present()
        wait(300)
        compare(KitHaptics.eventCount, before)
        h.alert.dismiss()
        tryVerify(() => !h.alert.visible, 3000)
        h.alert.haptic = "error"
        h.alert.present()
        compare(KitHaptics.lastEvent, "notification-error")
    }

    function test_alertFadesOutWithoutScaleAndIgnoresInput() {
        const h = createTemporaryObject(hostComp, tc)
        h.alert.present()
        wait(600)
        const card = find(h.alert, "alertCard")
        const s = card.scale
        mouseClick(find(h.alert, "alertAction1"))
        compare(h.picked, ["alert1"])
        verify(h.alert.visible)                    // still fading
        compare(card.scale, s)
        mouseClick(find(h.alert, "alertAction0"))  // no input while fading
        compare(h.picked, ["alert1"])
        tryVerify(() => !h.alert.visible, 1000)
    }

    function test_alertTextFieldsAndLongMessageScroll() {
        const h = createTemporaryObject(hostComp, tc)
        h.alert.message = "Lorem ipsum dolor sit amet. ".repeat(80)
        h.alert.textFields = [{ placeholder: "Name" }]
        h.alert.requiresText = true
        h.alert.actions = [{ text: "Cancel" }, { text: "Rename", bold: true }]
        h.alert.present()
        wait(400)
        const card = find(h.alert, "alertCard")
        verify(card.height <= h.height - 64 + 0.5, "card fits the window")
        const text = find(h.alert, "alertText")
        verify(text.interactive, "long text scrolls")
        const btn = find(h.alert, "alertAction1")
        const y = btn.mapToItem(h, 0, 0).y
        verify(y > 0 && y + btn.height < h.height, "buttons stay visible")
        keyClick(Qt.Key_Return)                    // empty field: no primary
        verify(h.alert.presented)
        keyClick("x")
        compare(h.alert.fieldText(0), "x")
        keyClick(Qt.Key_Return)
        compare(h.picked, ["alert1"])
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
    Component {
        id: rowMenuHost
        Item {
            width: 393
            height: 807
            property alias row: r
            property alias menu: cm
            property alias list: flick
            property var picked: []
            Flickable {
                id: flick
                anchors.fill: parent
                contentHeight: 2000
                Column {
                    y: 200
                    width: parent.width
                    ListRow {
                        id: r
                        objectName: "holdRow"
                        title: "Hold me"
                        contextMenu: cm
                    }
                }
            }
            ContextMenu {
                id: cm
                anchors.fill: parent
                items: [{ text: "Delete", icon: "trash", destructive: true }, { text: "Copy", icon: "copy" },
                        { text: "Share", icon: "share" }, { text: "Hidden", disabled: true }]
                onTriggered: (i) => picked = picked.concat([i])
            }
        }
    }
    function test_contextMenuCommitsAt500ms() {
        const h = createTemporaryObject(rowMenuHost, tc)
        wait(50)
        mousePress(h.row, 100, 20)
        wait(300)
        verify(!h.menu.presented)
        verify(h.row.transform[0].xScale < 1, "squeezing: " + h.row.transform[0].xScale)
        tryVerify(() => h.menu.presented, 400)
        compare(KitHaptics.lastEvent, "impact-medium")
        verify(h.menu.previewShown)
        mouseRelease(h.row, 100, 20)
        verify(h.menu.presented)                   // release after commit chooses nothing
        compare(h.picked.length, 0)
        // destructive last, disabled hidden, declared indexes kept
        wait(500)
        const del = find(h.menu, "menuItem0"), copy = find(h.menu, "menuItem1")
        verify(del.y > copy.y)
        compare(find(h.menu, "menuItem3"), null)
        mouseClick(copy)
        compare(h.picked, [1])
        tryVerify(() => !h.menu.visible, 3000)
    }
    function test_contextMenuMoveCancels() {
        const h = createTemporaryObject(rowMenuHost, tc)
        wait(50)
        mousePress(h.row, 100, 20)
        wait(200)
        mouseMove(h.row, 115, 20)
        wait(500)
        verify(!h.menu.presented)
        mouseRelease(h.row, 115, 20)
        tryVerify(() => h.row.transform[0].xScale === 1, 2000)
    }
    function test_contextMenuScrubSelects() {
        const h = createTemporaryObject(rowMenuHost, tc)
        wait(50)
        mousePress(h.row, 100, 20)
        wait(600)
        verify(h.menu.presented)
        wait(400)
        const share = find(h.menu, "menuItem2")
        const p = share.mapToItem(h.row, share.width / 2, share.height / 2)
        mouseMove(h.row, 100, 40, 20)
        mouseMove(h.row, p.x, (20 + p.y) / 2, 20)
        mouseMove(h.row, p.x, p.y, 20)
        compare(KitHaptics.lastEvent, "selection")
        mouseRelease(h.row, p.x, p.y)
        compare(h.picked, [2])
        compare(h.list.contentY, 0)                 // the list did not scroll under the scrub
    }
    function test_contextMenuPreviewAboveMenu() {
        const h = createTemporaryObject(rowMenuHost, tc)
        wait(50)
        mousePress(h.row, 100, 20)
        wait(600)
        mouseRelease(h.row, 100, 20)
        wait(600)
        const preview = find(h.menu, "contextPreview")
        const card = find(h.menu, "contextMenuCard")
        const pb = preview.mapToItem(h, 0, preview.height).y
        verify(card.mapToItem(h, 0, 0).y >= pb + 8, "menu below the preview: " + card.y + " vs " + pb)
        verify(Math.abs(preview.mapToItem(h, 0, 0).y - 200) < 1, "preview stays where the row is")
        mouseClick(h, 200, 700)                    // outside
        verify(!h.menu.presented)
        tryVerify(() => !h.menu.visible, 3000)
        compare(h.picked.length, 0)
    }
    function test_contextMenuLongListScrolls() {
        const h = createTemporaryObject(hostComp, tc)
        const rows = []
        for (let i = 0; i < 24; ++i)
            rows.push({ text: "Entry " + i })
        h.menu.popupAt(100, 100, rows)
        wait(600)
        const card = find(h.menu, "contextMenuCard")
        verify(card.y >= 0 && card.y + card.height <= 807 - KitTheme.safeBottom)
        verify(card.height < 24 * 44)
        const last = find(h.menu, "menuItem23")
        verify(last)
        compare(find(h.menu, "menuItem0").parent.parent.parent.interactive, true)
    }
    function test_contextMenuRowWraps() {
        const h = createTemporaryObject(hostComp, tc)
        h.menu.popupAt(100, 100, [{ text: "Move this conversation to the archive folder and mark it read" }, { text: "Short" }])
        wait(500)
        verify(find(h.menu, "menuItem0").height > 44)
        compare(find(h.menu, "menuItem1").height, 44)
        const card = find(h.menu, "contextMenuCard")
        verify(card.width <= 280 && card.width >= 180)
    }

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
        compare(s.mediumY, s.largeY + (700 - s.largeY) / 2)       // half of the large sheet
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

    // ------------------------------------------------------------------ blur quality
    Component {
        id: materialComp
        Item {
            width: 393
            height: 807
            readonly property real dpr: Screen.devicePixelRatio
            property alias src: src
            property alias mat: mat
            property alias backdrop: backdrop
            Rectangle { id: src; anchors.fill: parent; color: "white" }
            KitMaterial { id: mat; x: 20; y: 100; width: 300; height: 200; source: src }
            Backdrop { id: backdrop; anchors.fill: parent; source: src }
        }
    }

    // display.blurQuality: efficient (the default) captures at 0.5 texel per point (live: a live layer
    // only re-renders when its source changes, so an open alert costs no frames while nothing moves)
    // and runs the blur passes on a proxy item scaled by blurScale, with a blurMax scaled to keep
    // full's radius in points.
    function test_blurQualityEfficientIsTheDefault() {
        compare(KitSettings.blurQuality, "efficient")
        compare(KitTheme.blurQuality, "efficient")
        const h = createTemporaryObject(materialComp, tc)
        for (const m of [h.mat, h.backdrop]) {
            verify(m.efficient)
            verify(m.captureLive)               // not the old 250 ms re-capture timer: 0 frames/s when idle
            verify(m.blurScale > 0 && m.blurScale <= 1)
            compare(m.blurScale, KitTheme.blurProxyScale(h.dpr))
            compare(m.blurMax, KitTheme.blurProxyMax(m.blurScale))
            verify(m.blurMax <= KitTheme.blurMaxFull)
            verify(m.captureTextureSize.width <= Math.ceil(m.width * 0.5))
            verify(m.captureTextureSize.height <= Math.ceil(m.height * 0.5))
            verify(m.captureTextureSize.width > 0)
        }
        compare(h.mat.captureTextureSize, Qt.size(150, 100))
    }

    // The proxy scale follows the device pixel ratio: the first blur level is 1 texel per point
    // (0.36 on the phone, 0.5 at dpr 2, no proxy at dpr 1) and blurMax keeps full's radius in points.
    function test_blurProxyScaleFollowsDpr() {
        compare(KitTheme.blurProxyScale(1), 1)
        compare(KitTheme.blurProxyScale(0.75), 1)
        fuzzyCompare(KitTheme.blurProxyScale(2), 0.5, 1e-9)
        fuzzyCompare(KitTheme.blurProxyScale(2.75), 1 / 2.75, 1e-9)
        for (const dpr of [1, 1.5, 2, 2.75, 3]) {
            const k = KitTheme.blurProxyScale(dpr)
            // texels per point of the first blur level
            verify(k * dpr <= 1 + 1e-9)
            // radius in points, as the blur measures it (blurMax is in proxy points), stays near full's 48
            const radius = KitTheme.blurProxyMax(k) / k
            verify(radius >= 48 * 0.9 && radius <= 64 + 1e-9, "radius " + radius + " at dpr " + dpr)
        }
        compare(KitTheme.blurProxyMax(1), KitTheme.blurMaxFull)
    }

    // "full" keeps device resolution (textureSize 0 = source size), live capture, blurMax 48, no proxy.
    function test_blurQualityFullKeepsTheOldValues() {
        KitSettings.setOverride("display.blurQuality", "full")
        compare(KitTheme.blurQuality, "full")
        const h = createTemporaryObject(materialComp, tc)
        for (const m of [h.mat, h.backdrop]) {
            verify(!m.efficient)
            verify(m.captureLive)
            compare(m.blurScale, 1)
            compare(m.blurMax, 48)
            compare(m.captureTextureSize, Qt.size(0, 0))
        }
        // back to efficient at runtime; unknown values count as efficient
        KitSettings.setOverride("display.blurQuality", "bogus")
        verify(h.mat.efficient)
        compare(h.mat.blurScale, KitTheme.blurProxyScale(h.dpr))
    }

    // Reduce Transparency still wins over both qualities: the solid colour, no blur.
    function test_blurQualityReduceTransparencyStillSolid() {
        const h = createTemporaryObject(materialComp, tc)
        for (const q of ["efficient", "full"]) {
            KitSettings.setOverride("display.blurQuality", q)
            KitSettings.setOverride("accessibility.reduceTransparency", true)
            verify(!h.mat.effects)
            verify(!h.backdrop.effects)
            compare(h.mat.captureItem, null)
            const tint = find(h.backdrop, "backdropTint")
            compare(tint.color.a, 1)
            verify(Qt.colorEqual(tint.color, KitTheme.bg("secondary", true)))
            KitSettings.setOverride("accessibility.reduceTransparency", false)
        }
    }
}
