import QtQuick
import QtTest
import Tessera.Kit

// Lists: swipe actions, sections, model-backed lists.
TestCase {
    id: tc
    name: "KitLists"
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

    // Slow horizontal drag (no flick) with small steps, optionally held.
    function hdrag(item, x0, y, x1, release, steps, delay) {
        const n = steps === undefined ? 16 : steps
        mousePress(item, x0, y)
        for (let i = 1; i <= n; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / n, y, delay === undefined ? 30 : delay)
        if (release !== false)
            mouseRelease(item, x1, y)
    }

    function init() {
        KitHaptics.reset()
    }

    Component {
        id: listComp
        InsetGroupedList {
            width: 393
            height: 600
            property alias a: rowA
            property alias b: rowB
            property int clicks: 0
            property string last: ""
            ListSection {
                header: "Swipe"
                SwipeActions {
                    id: rowA
                    objectName: "rowA"
                    actions: [{ name: "delete", text: "Delete", style: "destructive" }, { name: "flag", text: "Flag", color: KitTheme.orange }]
                    leadingActions: [{ name: "pin", text: "Pin", icon: "star", color: KitTheme.orange }]
                    onTriggered: (n) => last = n
                    ListRow { title: "Row A"; onClicked: clicks++ }
                }
                SwipeActions {
                    id: rowB
                    objectName: "rowB"
                    actions: [{ name: "archive", text: "Archive", color: KitTheme.teal }]
                    onTriggered: (n) => last = n
                    ListRow { title: "Row B" }
                }
                Repeater {
                    model: 30
                    delegate: ListRow { required property int index; title: "Filler " + index }
                }
            }
        }
    }

    function rowCenter(list, row) {
        return row.mapToItem(list, row.width / 2, row.height / 2)
    }

    function test_restingRowDrawsNoActionLayer() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        verify(!find(l.a, "trailingActionLayer").visible)
        verify(!find(l.a, "leadingActionLayer").visible)
        l.a.open()
        tryVerify(() => Math.abs(l.a.revealed - l.a.maxReveal) < 1, 2000)
        verify(find(l.a, "trailingActionLayer").visible)
        // actions[0] is the edge-most button
        const del = find(l.a, "swipeAction_delete")
        const flag = find(l.a, "swipeAction_flag")
        verify(del.x > flag.x, "delete at the edge")
        fuzzyCompare(del.x + del.width, l.a.width, 0.5)
    }

    function test_scrollingTheListClosesTheOpenRow() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        l.a.open()
        tryVerify(() => l.a.opened && l.a.revealed > 100, 2000)
        mousePress(l, 200, 500)
        for (let i = 1; i <= 10; ++i)
            mouseMove(l, 200, 500 - i * 10, 30)
        mouseRelease(l, 200, 400)
        wait(500)
        verify(!l.a.opened)
        tryVerify(() => l.a.revealed < 1, 2000)
    }

    function test_swipingAnotherRowClosesTheFirst() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        l.a.open()
        tryVerify(() => l.a.opened, 2000)
        const c = rowCenter(l, l.b)
        hdrag(l, 330, c.y, 230)
        tryVerify(() => l.b.opened, 2000)
        tryVerify(() => !l.a.opened && l.a.revealed < 1, 2000)
    }

    function test_tapOnOpenRowOnlyCloses() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        l.a.open()
        tryVerify(() => Math.abs(l.a.revealed - l.a.maxReveal) < 1, 2000)
        const c = rowCenter(l, l.a)
        mouseClick(l, 60, c.y)
        tryVerify(() => !l.a.opened, 1000)
        compare(l.clicks, 0)
        // closed again: a tap activates the row
        tryVerify(() => l.a.revealed < 1, 2000)
        mouseClick(l, 200, c.y)
        compare(l.clicks, 1)
    }

    function test_tapElsewhereCloses() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        l.a.open()
        tryVerify(() => l.a.opened, 2000)
        mouseClick(l, 200, 400)
        tryVerify(() => !l.a.opened, 1000)
    }

    function test_fullSwipeExpandsEdgeActionAndPerforms() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        const c = rowCenter(l, l.b)
        const w = l.b.width
        // slow drag to 60% of the row, held
        hdrag(l, w - 20, c.y, w - 20 - 0.6 * w, false, 24, 30)
        verify(l.b.expanded)
        compare(KitHaptics.lastEvent, "impact-light")
        const btn = find(l.b, "swipeAction_archive")
        tryVerify(() => Math.abs(btn.width - l.b.revealed) <= 2, 1000)
        mouseRelease(l, w - 20 - 0.6 * w, c.y)
        compare(l.last, "archive")
        tryVerify(() => l.b.revealed < 1, 2000)
    }

    function test_fullSwipeBackBelowThresholdCollapsesExpansion() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        const c = rowCenter(l, l.b)
        const w = l.b.width
        hdrag(l, w - 20, c.y, w - 20 - 0.6 * w, false, 24, 30)
        verify(l.b.expanded)
        const n = KitHaptics.eventCount
        for (let i = 1; i <= 8; ++i)
            mouseMove(l, w - 20 - 0.6 * w + i * 15, c.y, 30)
        verify(!l.b.expanded)
        compare(KitHaptics.eventCount, n + 1)
        // rest the finger, then lift: released past half the buttons, no momentum
        mouseMove(l, w - 20 - 0.6 * w + 121, c.y, 200)
        mouseMove(l, w - 20 - 0.6 * w + 121, c.y, 200)
        mouseRelease(l, w - 20 - 0.6 * w + 121, c.y)
        tryVerify(() => l.b.opened, 2000)      // released past half the buttons: stays open
        compare(l.last, "")
    }

    function test_destructiveFullSwipeCollapsesThenTriggers() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        const c = rowCenter(l, l.a)
        const w = l.a.width
        const h = l.a.height
        hdrag(l, w - 20, c.y, w - 20 - 0.7 * w, true, 24, 30)
        compare(KitHaptics.lastEvent, "impact-medium")
        compare(l.last, "")                       // not yet: the row slides away first
        tryVerify(() => l.a.height < h / 2, 1500)
        tryCompare(l, "last", "delete", 2000)
        // the app kept the item: the row comes back
        tryVerify(() => Math.abs(l.a.height - h) < 1 && l.a.revealed < 1, 3000)
    }

    function test_leadingActions() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        const c = rowCenter(l, l.a)
        hdrag(l, 60, c.y, 160)
        tryVerify(() => l.a.opened && l.a.openSide === "leading", 2000)
        verify(find(l.a, "leadingActionLayer").visible)
        const pin = find(l.a, "swipeAction_pin")
        fuzzyCompare(pin.x, 0, 0.5)
        mouseClick(pin)
        compare(l.last, "pin")
        tryVerify(() => !l.a.opened && l.a.revealed < 1, 2000)
    }

    function test_verticalDragScrollsNotSwipes() {
        const l = createTemporaryObject(listComp, tc)
        wait(50)
        const c = rowCenter(l, l.b)
        const y0 = l.contentY
        mousePress(l, 300, c.y + 200)
        for (let i = 1; i <= 10; ++i)
            mouseMove(l, 300 - i * 4, c.y + 200 - i * 12, 30)
        mouseRelease(l, 260, c.y + 80)
        tryVerify(() => !l.moving, 3000)
        verify(l.contentY > y0 + 40, "scrolled")
        compare(l.b.revealed, 0)
    }

    // Model-backed rows destroyed while open / animating: no warnings (any QWARN fails).
    Component {
        id: modelListComp
        ListView {
            width: 393
            height: 500
            model: ListModel {
                id: lm
                ListElement { name: "one" }
                ListElement { name: "two" }
                ListElement { name: "three" }
            }
            property alias lm: lm
            delegate: SwipeActions {
                required property string name
                objectName: "swipe_" + name
                width: ListView.view ? ListView.view.width : 393
                actions: [{ name: "delete", text: "Delete", style: "destructive" }]
                ListRow { title: name }
            }
        }
    }
    function test_rowsDestroyedWhileOpenOrMovingAreSilent() {
        const v = createTemporaryObject(modelListComp, tc)
        wait(50)
        const one = find(v, "swipe_one")
        one.open()
        wait(60)                                  // mid animation
        v.lm.remove(0)
        wait(50)
        const two = find(v, "swipe_two")
        hdrag(v, 360, two.mapToItem(v, 0, 20).y, 150, false, 10, 20)
        v.lm.clear()
        mouseRelease(v, 150, 20)
        wait(400)
        compare(v.count, 0)
    }

    // A closed row in a rounded card shows no action colour at its corners.
    Component {
        id: cardComp
        Rectangle {
            width: 393
            height: 160
            color: KitTheme.groupedBackground
            InsetGroupedList {
                anchors.fill: parent
                interactive: false
                ListSection {
                    SwipeActions {
                        actions: [{ name: "delete", text: "Delete", color: "#FF0000" }]
                        ListRow { title: "Only row" }
                    }
                }
            }
        }
    }
    function test_closedRowHasNoColourFringe() {
        const r = createTemporaryObject(cardComp, tc)
        wait(100)
        const img = grabImage(r)
        let red = 0
        for (let y = 0; y < r.height; ++y)
            for (let x = 0; x < r.width; ++x) {
                const p = img.pixel(x, y)
                if (p.r > 0.78 && p.g < 0.47 && p.b < 0.47)
                    ++red
            }
        compare(red, 0)
    }

    // ------------------------------------------------------------------ sections
    Component {
        id: hiddenSectionComp
        InsetGroupedList {
            width: 393
            height: 400
            property alias section: sec
            ListSection {
                id: sec
                visible: false
                header: "Later"
                ListRow { title: "Row" }
            }
        }
    }
    function test_footerSetWhileHiddenHasNoBindingLoop() {
        const l = createTemporaryObject(hiddenSectionComp, tc)
        wait(20)
        l.section.footer = "A footer that is set while the section is hidden."
        l.section.visible = true
        wait(50)
        verify(find(l.section, "sectionFooter").height > 10)
    }

    Component {
        id: bigListComp
        GroupedListView {
            width: 393
            height: 700
            sectionProperty: "letter"
            model: ListModel { id: bm }
            property alias bm: bm
            header: Item {
                width: 393
                height: 50
                property alias field: sf
                SearchField { id: sf; objectName: "headerSearch"; x: 16; width: 361 }
            }
            rowDelegate: Component {
                ListRow {
                    required property var model
                    required property int index
                    objectName: "row_" + model.name
                    title: model.name
                }
            }
            Component.onCompleted: {
                const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                for (let i = 0; i < letters.length; ++i)
                    for (let k = 0; k < 40; ++k)
                        bm.append({ letter: letters[i], name: letters[i] + k })
            }
        }
    }
    function visibleHeaders(v) {
        const out = []
        const kids = v.contentItem.children
        for (let i = 0; i < kids.length; ++i)
            if (kids[i].objectName === "sectionHeader" && kids[i].visible
                    && kids[i].y + kids[i].height > v.contentY && kids[i].y < v.contentY + v.height)
                out.push(kids[i])
        return out
    }
    function test_sectionHeadersFollowTheirSectionAfterJumps() {
        const v = createTemporaryObject(bigListComp, tc)
        wait(50)
        v.positionViewAtIndex(900, ListView.Beginning)
        wait(50)
        v.positionViewAtIndex(0, ListView.Beginning)
        wait(50)
        const hs = visibleHeaders(v)
        verify(hs.length > 0)
        for (let i = 0; i < hs.length; ++i) {
            // the first row below the header belongs to the header's section
            const row = v.itemAt(20, hs[i].y + hs[i].height + 5)
            verify(row !== null)
            compare(row.model.letter, hs[i].title)
        }
    }
    function test_rowIndexStaysBoundAfterRemove() {
        const v = createTemporaryObject(bigListComp, tc)
        wait(50)
        const r = find(v, "row_A1")
        compare(r.index, 1)
        v.bm.remove(0)
        compare(r.index, 0)
    }
    function test_headerFieldKeepsFocusWhileFiltering() {
        const v = createTemporaryObject(bigListComp, tc)
        wait(50)
        compare(v.currentIndex, -1)
        const f = v.headerItem.field
        f.forceActiveFocus()
        f.textEdited.connect((t) => {
            const keep = []
            for (let i = 0; i < v.bm.count; ++i)
                if (v.bm.get(i).name.indexOf(t.toUpperCase()) === 0)
                    keep.push({ letter: v.bm.get(i).letter, name: v.bm.get(i).name })
            v.bm.clear()
            for (let k = 0; k < keep.length; ++k)
                v.bm.append(keep[k])
        })
        keyClick(Qt.Key_B)
        keyClick(Qt.Key_1)
        keyClick(Qt.Key_2)
        compare(f.text, "b12")
        verify(find(f, "searchInput").activeFocus)
    }

    // ---- geometry is current before the next frame
    // Typing into a search field shows and hides sections; a tap that arrives before the next
    // frame (a busy phone, or a test that taps right after typing) must land on the rows where
    // they now are. The sections and the list lay out synchronously (KitLayout.immediate).
    Component {
        id: searchListComp
        InsetGroupedList {
            id: sl
            width: 393
            height: 807
            property string query: ""
            property int tapped: -1
            readonly property var names: ["Wi-Fi", "Bluetooth", "Mobile Data", "Notifications", "Sounds",
                                          "Focus", "Screen Time", "General", "Control Center", "Display",
                                          "Brightness", "Wallpaper", "Battery", "Privacy"]
            readonly property var results: query === "" ? [] : names.filter((n) => n.toLowerCase().indexOf(query) >= 0)
            Item {
                width: parent.width
                height: 52
                SearchField {
                    objectName: "field"
                    x: 16
                    y: 8
                    width: parent.width - 32
                    onTextEdited: (t) => sl.query = t
                }
            }
            ListSection {
                objectName: "browse"
                visible: sl.query === ""
                header: "All"
                Repeater {
                    model: sl.names
                    ListRow {
                        required property string modelData
                        required property int index
                        objectName: "row-" + modelData
                        title: modelData
                        chevron: true
                        onClicked: sl.tapped = 100 + index
                    }
                }
            }
            ListSection {
                objectName: "results"
                visible: sl.results.length > 0
                header: "Results"
                Repeater {
                    model: sl.results
                    ListRow {
                        required property string modelData
                        required property int index
                        objectName: "result-" + modelData
                        title: modelData
                        // A wrapping subtitle on the second result: rows of different heights.
                        subtitle: index === 1 ? "A longer line under the title that wraps onto a second line in the row" : ""
                        onClicked: sl.tapped = index
                    }
                }
            }
        }
    }
    function test_tapRightAfterTheSectionsChangedHitsTheRow() {
        const l = createTemporaryObject(searchListComp, tc)
        waitForRendering(l)
        // Programmatic change: no event loop turn (and so no polish pass) before the tap.
        l.query = "o"
        const hit = find(l, "result-Control Center")
        verify(hit)
        const before = hit.mapToItem(l, 0, 0)
        verify(before.y < 400, "results start near the top, not below the hidden browse rows: " + before.y)
        // Rows stack by their own heights (the second one wraps).
        const r1 = find(l, "result-" + l.results[1])
        const r2 = find(l, "result-" + l.results[2])
        verify(r1.height > find(l, "result-" + l.results[0]).height)
        compare(r2.y, r1.y + r1.height)
        mouseClick(hit)
        compare(l.tapped, l.results.indexOf("Control Center"))
        // The position does not move once a frame is drawn.
        waitForRendering(l)
        const after = hit.mapToItem(l, 0, 0)
        compare(after.y, before.y)
        // Back to browsing: the browse rows are tappable at once.
        l.query = ""
        const row = find(l, "row-Battery")
        mouseClick(row)
        compare(l.tapped, 100 + l.names.indexOf("Battery"))
    }
    function test_typingThenTappingAResultNeedsNoWait() {
        const l = createTemporaryObject(searchListComp, tc)
        waitForRendering(l)
        mouseClick(find(l, "field"))
        keyClick("b")
        keyClick("r")
        compare(l.query, "br")
        mouseClick(find(l, "result-Brightness"))      // no wait, no rendering in between
        compare(l.tapped, l.results.indexOf("Brightness"))
    }

    // ---- empty states
    Component {
        id: emptyComp
        EmptyState { width: 393; height: 600 }
    }
    function test_emptyStateSearchPreset() {
        const e = createTemporaryObject(emptyComp, tc, { kind: "search", query: "xy" })
        verify(find(e, "emptyTitle").text.indexOf("xy") >= 0, find(e, "emptyTitle").text)
        compare(find(e, "emptyMessage").text, "Check the spelling or try a new search.")
        verify(!find(e, "emptyAction").visible)
        // an explicit title wins over the preset
        e.title = "No Results"
        compare(find(e, "emptyTitle").text, "No Results")
    }
    function test_emptyStateErrorRetryAndSecondaryAction() {
        const e = createTemporaryObject(emptyComp, tc, { kind: "error", message: "Offline", secondaryActionText: "Settings" })
        let retries = 0
        let second = 0
        e.action.connect(() => retries++)
        e.secondaryAction.connect(() => second++)
        const a = find(e, "emptyAction")
        verify(a.visible)
        compare(a.text, "Try Again")
        mouseClick(a)
        compare(retries, 1)
        mouseClick(find(e, "emptySecondaryAction"))
        compare(second, 1)
    }
    function test_emptyStateFadesInWhenShownAgain() {
        const e = createTemporaryObject(emptyComp, tc, { title: "Nothing" })
        const t = find(e, "emptyTitle")
        compare(t.parent.opacity, 1, "no fade on first display")
        e.visible = false
        e.visible = true
        wait(30)
        verify(t.parent.opacity < 0.9, "fading in " + t.parent.opacity)
        tryCompare(t.parent, "opacity", 1, 2000)
        // sits a little above the centre
        const c = t.parent.mapToItem(e, 0, t.parent.height / 2).y
        verify(c < e.height / 2 - 20, "centre " + c)
    }
    function test_emptyStateLoadingShowsSpinner() {
        const e = createTemporaryObject(emptyComp, tc, { kind: "loading" })
        verify(find(e, "emptyTitle").text.indexOf("Loading") === 0)
        compare(find(e, "emptyIcon").children[1].visible, false)
    }
}
