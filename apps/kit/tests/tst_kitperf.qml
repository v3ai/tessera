import QtQuick
import QtTest
import Tessera.Kit

// Cheap performance guards: what a list pays per row (items, shapes, optional parts) and that a
// long GroupedListView only creates the rows near the viewport. Counts, not timings, so they hold
// on a loaded machine; the timings live in apps/tools/app-perf.sh and tessera-kit-bench.
TestCase {
    id: tc
    name: "KitPerf"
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
    function countItems(item, pred) {
        let n = pred === undefined || pred(item) ? 1 : 0
        for (let i = 0; i < item.children.length; ++i)
            n += countItems(item.children[i], pred)
        return n
    }
    function isShape(item) { return String(item).indexOf("QQuickShape") === 0 }
    function isVisibleShape(item) { return isShape(item) && item.visible }
    function isToggle(item) { return item.objectName === "rowSwitch" || item.objectName === "toggleKnob" }

    Component { id: plainRowComp; ListRow { width: 361; title: "Contact"; value: "Entry"; chevron: true } }
    Component {
        id: swipeRowComp
        SwipeActions {
            width: 361
            actions: [{ name: "delete", text: "Delete", style: "destructive" }, { name: "flag", text: "Flag" }]
            leadingActions: [{ name: "pin", text: "Pin" }]
            ListRow { title: "Meeting notes" }
        }
    }

    Component {
        id: shadowComp
        Item {
            width: 300; height: 400
            property alias shadow: sh
            KitShadow { id: sh; anchors.fill: parent; radius: 20; kind: "panel"; hollow: true }
        }
    }
    // Behind an opaque panel the shadow layers are rings: no layer fills the panel's middle.
    function test_hollowShadowLeavesTheMiddleEmpty() {
        const host = createTemporaryObject(shadowComp, tc)
        const layers = host.shadow.children.filter((c) => c.border !== undefined && c.visible)
        verify(layers.length >= 10)
        for (const r of layers) {
            compare(r.color.a, 0)
            verify(r.border.width > 20)
            // The hole stays inside the panel, inset by its corner radius.
            verify(r.x + r.border.width >= 20)
            verify(r.y + r.border.width >= 20)
            verify(r.x + r.width - r.border.width <= 300 - 20)
            verify(r.y + r.height - r.border.width <= 400 - 20)
        }
        host.shadow.hollow = false
        for (const r of layers)
            verify(r.color.a > 0 && r.border.width === 0)
    }

    // A resting swipe row is just its row: no buttons, no clip; the first swipe makes them.
    function test_swipeButtonsAreMadeOnFirstUse() {
        const s = createTemporaryObject(swipeRowComp, tc)
        verify(s)
        compare(find(s, "swipeAction_delete"), null)
        compare(find(s, "swipeAction_pin"), null)
        verify(!s.clip)
        const y = s.mapToItem(tc, 0, s.height / 2).y
        mousePress(tc, 300, y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, 300 - i * 20, y, 16)
        mouseRelease(tc, 140, y)
        tryVerify(() => s.opened && Math.abs(s.revealed - s.maxReveal) < 1, 3000)
        verify(s.clip)
        verify(find(s, "swipeAction_delete"))
        verify(find(s, "swipeAction_flag"))
        verify(s.maxReveal >= 2 * s.actionWidth)
        s.close()
        tryVerify(() => s.revealed === 0 && !s.clip, 3000)
    }
    Component { id: switchRowComp; ListRow { width: 361; title: "Airplane mode"; showSwitch: true } }

    // Overlays an app declares on its first screen cost nothing until they are presented: the
    // panels, rows and material are built at the first present and kept for the next one.
    Component {
        id: overlaysComp
        Item {
            width: 393; height: 807
            property alias sheet: sheet
            property alias menu: menu
            property alias alert: alert
            ActionSheet { id: sheet; anchors.fill: parent; title: "Delete?"; actions: [{ text: "Delete", destructive: true }] }
            ContextMenu { id: menu; anchors.fill: parent; items: [{ text: "Copy" }, { text: "Delete", destructive: true }] }
            Alert { id: alert; anchors.fill: parent; title: "Name"; textFields: [{ placeholder: "Name", text: "A" }]
                    actions: [{ text: "Cancel", role: "cancel" }, { text: "Save", role: "primary" }] }
        }
    }
    function test_overlaysAreBuiltOnFirstPresent() {
        const host = createTemporaryObject(overlaysComp, tc)
        for (const o of [host.sheet, host.menu, host.alert])
            verify(countItems(o) <= 4, "items in an unpresented overlay: " + countItems(o))
        compare(find(host, "cancel"), null)
        compare(find(host, "contextMenuCard"), null)
        compare(find(host, "alertCard"), null)
        compare(host.alert.fieldText(0), "")

        host.sheet.present()
        verify(find(host.sheet, "action0"))
        verify(find(host.sheet, "cancel"))
        host.sheet.dismiss()
        host.menu.popupAt(100, 100)
        tryVerify(() => find(host.menu, "menuItem0") !== null, 2000)
        host.menu.dismiss()
        host.alert.present()
        compare(host.alert.fieldText(0), "A")
        verify(find(host.alert, "alertAction1"))
        host.alert.dismiss()
        tryVerify(() => !host.sheet.visible && !host.menu.visible && !host.alert.visible, 3000)
        // Kept after dismissal: presenting again builds nothing.
        verify(find(host.sheet, "cancel"))
        verify(find(host.menu, "contextMenuCard"))
        verify(find(host.alert, "alertCard"))
    }

    function test_plainRowIsSmall() {
        const row = createTemporaryObject(plainRowComp, tc)
        // Title, value, chevron, separator, tap areas and the layout items: no switch, no icon
        // tile, no subtitle, no hold animation until a row needs them.
        verify(countItems(row) <= 20, "items in a plain row: " + countItems(row))
        compare(countItems(row, isToggle), 0)
        compare(countItems(row, isShape), 1)                  // the chevron
        compare(find(row, "rowSubtitle"), null)
        compare(row._holdFx, null)
        verify(find(row, "rowValue") !== null)
        compare(find(row, "rowValue").text, "Entry")
    }

    function test_optionalPartsComeAndGo() {
        const row = createTemporaryObject(plainRowComp, tc)
        row.subtitle = "Mobile"
        compare(find(row, "rowSubtitle").text, "Mobile")
        row.subtitle = ""
        tryCompare(row, "height", 44)
        row.checkmark = true
        compare(countItems(row, isShape), 2)
        row.iconName = "wifi"
        compare(countItems(row, isShape), 3)
        const sw = createTemporaryObject(switchRowComp, tc)
        verify(find(sw, "rowSwitch") !== null)
        mouseClick(find(sw, "rowSwitch"))
        verify(sw.checked)
    }

    ListModel { id: bigModel }
    property int rowsMade: 0
    Component {
        id: bigListComp
        GroupedListView {
            width: 393
            height: 807
            model: bigModel
            sectionProperty: "initial"
            rowDelegate: Component {
                ListRow {
                    required property var model
                    required property int index
                    title: model.name
                    value: "Entry"
                    chevron: true
                    Component.onCompleted: tc.rowsMade++
                }
            }
        }
    }

    function test_longListCreatesOnlyVisibleRows() {
        if (bigModel.count === 0) {
            const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            for (let i = 0; i < 2000; ++i)
                bigModel.append({ "name": "Contact " + i, "initial": letters[Math.floor(i / 77)] })
        }
        rowsMade = 0
        const list = createTemporaryObject(bigListComp, tc)
        waitForRendering(list)
        // A screen of 44 pt rows plus the cache buffer, not the model.
        verify(rowsMade < 60, "rows created at the top: " + rowsMade)
        list.positionViewAtEnd()
        waitForRendering(list)
        verify(rowsMade < 120, "rows created after jumping to the end: " + rowsMade)

        // Middle cells draw their card as a plain rectangle, only a section's first and last
        // cell carries the rounded shape.
        let cells = 0
        let shapes = 0
        const kids = list.contentItem.children
        for (let i = 0; i < kids.length; ++i) {
            const c = kids[i]
            if (c.objectName !== "groupedCell" || !c.visible || !c.rowItem)
                continue
            cells++
            const card = find(c, "cellCard")
            if (!c.isFirst && !c.isLast) {
                verify(card._flat, "middle cell card is flat")
                compare(countItems(card, isVisibleShape), 0)
            }
            shapes += card._flat ? 0 : 1
        }
        verify(cells > 10)
        verify(shapes <= 4, "rounded cards in view: " + shapes)
    }
}
