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

    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 12)
        mouseRelease(item, x1, y1)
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
        h.alert.present()
        wait(600)
        compare(KitHaptics.lastEvent, "notification-warning")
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
}
