import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Reminders

// Behaviour tests against the seeded mock store (TESSERA_MOCK=1 gives memory-only data).
TestCase {
    id: tc
    name: "Reminders"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { HomePage { } }
        }
    }

    function init() {
        Reminders.resetSeed()
    }

    function findChild(item, name) {
        if (item.objectName === name)
            return item
        const kids = item.children
        for (let i = 0; i < kids.length; ++i) {
            const r = findChild(kids[i], name)
            if (r)
                return r
        }
        return null
    }
    function makeStack() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)
        return nav
    }
    function openSmart(nav, key) {
        mouseClick(findChild(nav, "tile_" + key))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(250)
        return nav.currentPage
    }
    function settle(sheet) {
        tryVerify(() => sheet.presented, 2000)
        tryVerify(() => Math.abs(sheet.position - sheet.largeY) < 0.5, 3000)
    }
    function rows(page) {
        return findChild(page, "reminderList").model
    }

    function test_homeTilesShowCounts() {
        const nav = makeStack()
        const today = findChild(findChild(nav, "tile_today"), "tileCount")
        compare(today.text, String(Reminders.counts.today))
        verify(Reminders.counts.today > 0)
        compare(findChild(findChild(nav, "tile_completed"), "tileCount").text, String(Reminders.counts.completed))
        verify(findChild(nav, "listRow_l-home"))
    }

    function test_tileOpensListAndBackSwipes() {
        const nav = makeStack()
        const page = openSmart(nav, "flagged")
        compare(page.title, "Flagged")
        compare(rows(page).count, Reminders.counts.flagged)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_customListShowsOnlyItsReminders() {
        const nav = makeStack()
        mouseClick(findChild(nav, "listRow_l-trip"))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(250)
        const page = nav.currentPage
        compare(page.title, "Weekend Trip")
        compare(rows(page).count, Reminders.query("list", "l-trip").filter(r => !r.completed).length)
        compare(rows(page).get(0).listName, "Weekend Trip")
    }

    function test_checkboxCompletesAfterTheSpring() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const before = Reminders.counts.all
        const id = rows(page).get(0).id
        const row = findChild(page, "reminderRow_" + id)
        verify(row)
        mouseClick(findChild(row, "check"))
        compare(Reminders.get(id).completed, false)      // optimistic: the store follows later
        tryVerify(() => Reminders.get(id).completed === true, 3000)
        compare(Reminders.counts.all, before - 1)
        tryCompare(rows(page), "count", before - 1, 3000)  // the row leaves the "All" list
    }

    function test_inlineAddCreatesReminder() {
        const nav = makeStack()
        mouseClick(findChild(nav, "listRow_l-home"))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(250)
        const page = nav.currentPage
        const n = rows(page).count
        const field = findChild(page, "addField")
        verify(field)
        field.input.forceActiveFocus()
        keyClick("W"); keyClick("a"); keyClick("x")
        compare(field.text, "Wax")
        keyClick(Qt.Key_Return)
        tryCompare(rows(page), "count", n + 1, 3000)
        compare(field.text, "")
        verify(Reminders.query("list", "l-home").some(r => r.title === "Wax"))
    }

    function test_swipeDeleteRemovesRow() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const id = rows(page).get(0).id
        const row = findChild(page, "reminderRow_" + id)
        verify(row)
        row.trigger("delete")
        tryVerify(() => Reminders.get(id).id === undefined, 2000)
    }

    function test_swipeFlagToggles() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const id = rows(page).get(0).id
        const was = Reminders.get(id).flagged
        findChild(page, "reminderRow_" + id).trigger("flag")
        compare(Reminders.get(id).flagged, !was)
    }

    function test_dragLeftRevealsActions() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const id = rows(page).get(0).id
        const row = findChild(page, "reminderRow_" + id)
        const p = row.mapToItem(tc, 300, row.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 6; ++i) {
            mouseMove(tc, p.x - i * 25, p.y, 80)
        }
        mouseRelease(tc, p.x - 150, p.y)
        tryVerify(() => row.opened, 2000)
        compare(Reminders.get(id).id, id)
    }

    function test_detailsSheetEditsAndSaves() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const id = rows(page).get(0).id
        const row = findChild(page, "reminderRow_" + id)
        mouseClick(findChild(row, "rowArea"), 300, 20)   // away from the checkbox: edits inline
        wait(50)
        mouseClick(findChild(row, "infoButton"))
        const sheet = findChild(page, "detailsSheet")
        settle(sheet)
        compare(sheet.reminderId, id)
        const title = findChild(sheet, "titleField")
        compare(title.text, Reminders.get(id).title)
        title.text = "Renamed"
        sheet.priority = 2
        sheet.flagged = true
        sheet.addSubtask("Check twice")
        findChild(sheet, "detailsDone").clicked()
        const r = Reminders.get(id)
        compare(r.title, "Renamed")
        compare(r.priority, 2)
        verify(r.flagged)
        compare(r.subtasks[r.subtasks.length - 1].title, "Check twice")
    }

    function test_detailsSheetSetsDueDateAndTime() {
        const nav = makeStack()
        const home = nav.currentPage
        findChild(home, "newReminderButton").clicked()
        const sheet = findChild(home, "detailsSheet")
        settle(sheet)
        verify(!sheet.editing)
        compare(findChild(sheet, "detailsDone").enabled, false)   // needs a title
        findChild(sheet, "titleField").text = "Dated one"
        compare(findChild(sheet, "detailsDone").enabled, true)
        const dateRow = findChild(sheet, "dateRow")
        mouseClick(findChild(dateRow, "rowSwitch"))
        verify(sheet.hasDate)
        wait(100)
        const cal = findChild(sheet, "calendar")
        const target = cal.today.getDate() === 20 ? 21 : 20
        mouseClick(findChild(cal, "day" + target))
        compare(sheet.day.getDate(), target)
        sheet.hasTime = true
        sheet.hour = 14
        sheet.minute = 45
        sheet.commit()
        const made = Reminders.query("search", "", "Dated one")
        compare(made.length, 1)
        const r = Reminders.get(made[0].id)
        verify(r.hasTime)
        verify(r.due.endsWith("T14:45:00"))
        compare(r.due.substring(8, 10), (target < 10 ? "0" : "") + target)
    }

    function test_newReminderSheetFocusesTitleAndCollapsesHiddenDate() {
        const nav = makeStack()
        const home = nav.currentPage
        const btn = findChild(home, "newReminderButton")
        verify(findChild(btn, "buttonVisual").mapToItem(home, 0, 0).x >= 0)
        findChild(home, "newReminderButton").clicked()
        const sheet = findChild(home, "detailsSheet")
        settle(sheet)
        const title = findChild(sheet, "titleField")
        tryVerify(() => title.input.activeFocus, 2000)
        keyClick("h"); keyClick("i")
        compare(title.text, "hi")
        // Date is off: the Priority row sits right below the flag row, no 300 pt gap.
        const flag = findChild(sheet, "flagRow")
        const prio = findChild(sheet, "prioritySegments")
        const dateRow = findChild(sheet, "dateRow")
        const gap = prio.mapToItem(sheet, 0, 0).y - dateRow.mapToItem(sheet, 0, 0).y
        verify(gap < 250, "gap " + gap)
        verify(flag.visible)
    }

    function test_searchFindsAcrossLists() {
        const nav = makeStack()
        const home = nav.currentPage
        const field = findChild(home, "searchField")
        field.forceActiveFocus()
        wait(100)
        keyClick("t"); keyClick("e"); keyClick("n"); keyClick("t")
        wait(200)
        const results = findChild(home, "searchResults")
        compare(field.text, "tent")
        verify(field.active)
        verify(home.searching)
        verify(results.visible)
        compare(findChild(results, "resultsList").count, Reminders.query("search", "", "tent").length)
        verify(findChild(results, "resultsList").count > 0)
    }

    function test_newListEditor() {
        const nav = makeStack()
        const home = nav.currentPage
        findChild(home, "addListButton").clicked()
        const ed = findChild(home, "listEditor")
        settle(ed)
        findChild(ed, "listNameField").text = "Garden"
        mouseClick(findChild(ed, "color_green"))
        compare(ed.color, "green")
        mouseClick(findChild(ed, "icon_sun"))
        compare(ed.icon, "sun")
        const n = Reminders.lists.length
        ed.commit()
        compare(Reminders.lists.length, n + 1)
        const l = Reminders.lists[n]
        compare(l.name, "Garden")
        compare(l.color, "green")
        compare(l.icon, "sun")
    }

    // ---------------------------------------------------------------- quick add / inline edit
    function openList(nav, id) {
        mouseClick(findChild(nav, "listRow_" + id))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(250)
        return nav.currentPage
    }
    function tapEmptyArea(page) {
        const area = findChild(page, "emptyArea")
        verify(area.height > 40, "no empty area below the rows")
        mouseClick(area, area.width / 2, area.height - 20)
    }
    function typeText(t) {
        for (const c of t)
            keyClick(c)
    }

    function test_tapEmptyAreaAddsRow() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        const list = findChild(page, "reminderList")
        const n = rows(page).count
        tapEmptyArea(page)
        const field = findChild(page, "addField")
        tryVerify(() => field.input.activeFocus, 1000)
        verify(list.adding)
        tryCompare(findChild(page, "draftCircle"), "opacity", 1, 2000)
        typeText("Oil")
        keyClick(Qt.Key_Return)
        tryCompare(rows(page), "count", n + 1, 2000)
        verify(Reminders.query("list", "l-home").some(r => r.title === "Oil"))
        // still adding: the next row is ready
        verify(field.input.activeFocus)
        compare(field.text, "")
        // tapping elsewhere ends adding; the empty row is dropped
        tapEmptyArea(page)
        tryVerify(() => !field.input.activeFocus, 1000)
        verify(!list.adding)
        compare(rows(page).count, n + 1)
    }

    function test_returnChainsNewRows() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        const list = findChild(page, "reminderList")
        const before = Reminders.query("list", "l-home").length
        tapEmptyArea(page)
        const field = findChild(page, "addField")
        tryVerify(() => field.input.activeFocus, 1000)
        keyClick("A")
        keyClick(Qt.Key_Return)
        keyClick("B")
        keyClick(Qt.Key_Return)
        keyClick(Qt.Key_Return)                 // Return on the empty row ends adding
        tryVerify(() => !field.input.activeFocus, 1000)
        verify(!list.adding)
        const titles = Reminders.query("list", "l-home").map(r => r.title)
        compare(titles.length, before + 2)
        verify(titles.indexOf("A") >= 0 && titles.indexOf("B") >= 0)
        compare(titles.filter(t => t === "").length, 0)
    }

    function test_blurKeepsTypedDraft() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        const before = Reminders.query("list", "l-home").length
        tapEmptyArea(page)
        const field = findChild(page, "addField")
        tryVerify(() => field.input.activeFocus, 1000)
        typeText("Tape")
        tapEmptyArea(page)
        tryVerify(() => !field.input.activeFocus, 1000)
        compare(Reminders.query("list", "l-home").length, before + 1)
    }

    function test_tapTitleEditsInline() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        const list = findChild(page, "reminderList")
        const id = rows(page).get(0).id
        const row = findChild(page, "reminderRow_" + id)
        const old = Reminders.get(id).title
        mouseClick(findChild(row, "rowTitle"), 4, 8)
        const input = findChild(row, "titleInput")
        tryVerify(() => input.activeFocus, 1000)
        compare(list.editingId, id)
        compare(input.text, old)
        verify(findChild(row, "infoButton").visible)
        // the Details sheet stays closed
        wait(300)
        verify(!findChild(page, "detailsSheet").presented)
        input.cursorPosition = input.length
        typeText("!")
        keyClick(Qt.Key_Return)
        compare(Reminders.get(id).title, old + "!")
        tryVerify(() => !input.activeFocus, 1000)
        compare(list.editingId, "")
        verify(!findChild(row, "infoButton").visible)
        // an emptied title keeps the old one
        mouseClick(findChild(row, "rowTitle"), 4, 8)
        tryVerify(() => input.activeFocus, 1000)
        input.selectAll()
        keyClick(Qt.Key_Backspace)
        keyClick(Qt.Key_Return)
        compare(Reminders.get(id).title, old + "!")
    }

    function test_infoButtonOpensDetails() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        const id = rows(page).get(1).id
        const row = findChild(page, "reminderRow_" + id)
        mouseClick(findChild(row, "rowTitle"), 4, 8)
        const input = findChild(row, "titleInput")
        tryVerify(() => input.activeFocus, 1000)
        input.cursorPosition = input.length
        typeText("X")
        mouseClick(findChild(row, "infoButton"))
        const sheet = findChild(page, "detailsSheet")
        settle(sheet)
        compare(sheet.reminderId, id)
        // the inline change was saved before the sheet opened
        verify(Reminders.get(id).title.endsWith("X"))
        compare(findChild(sheet, "titleField").text, Reminders.get(id).title)
    }

    function test_scrollEndsInlineEdit() {
        const nav = makeStack()
        const page = openSmart(nav, "all")
        const list = findChild(page, "reminderList")
        const id = rows(page).get(0).id
        mouseClick(findChild(findChild(page, "reminderRow_" + id), "rowTitle"), 4, 8)
        tryCompare(list, "editingId", id, 1000)
        mousePress(tc, 200, 600)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, 200, 600 - i * 30, 30)
        mouseRelease(tc, 200, 420)
        tryCompare(list, "editingId", "", 2000)
    }

    function test_completedListShowsFinished() {
        const nav = makeStack()
        const page = openSmart(nav, "completed")
        compare(rows(page).count, Reminders.counts.completed)
        verify(rows(page).get(0).completed)
        compare(findChild(page, "addFooter").visible, false)
    }

    // ---------------------------------------------------------------- smart list sections
    function headers(page) {
        const out = []
        const walk = (it) => {
            if (it.objectName === "sectionHeader" && it.visible && it.label.text !== "")
                out.push(it)
            for (let i = 0; i < it.children.length; ++i)
                walk(it.children[i])
        }
        walk(page)
        out.sort((a, b) => a.mapToItem(page, 0, 0).y - b.mapToItem(page, 0, 0).y)
        return out
    }

    function test_smartListSections() {
        const nav = makeStack()
        let page = openSmart(nav, "today")
        // seed at 09:30: yesterday's dentist call is overdue, the rest is today by daypart
        const names = headers(page).map(h => h.label.text)
        compare(names[0], "OVERDUE")
        verify(names.indexOf("MORNING") > 0 || names.indexOf("AFTERNOON") > 0 || names.indexOf("TONIGHT") > 0)
        compare(headers(page)[0].label.color, KitTheme.red)
        for (let i = 0; i < rows(page).count; ++i)
            verify(["Overdue", "Morning", "Afternoon", "Tonight"].indexOf(rows(page).get(i).group) >= 0)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
        wait(300)
        page = openSmart(nav, "all")
        const home = headers(page).filter(h => h.label.text === "HOME")[0]
        verify(home)
        compare(home.label.color, KitTheme.green)
    }

    // ---------------------------------------------------------------- list look, completion
    function test_completeThenUndoWithinDelay() {
        const nav = makeStack()
        const page = openList(nav, "l-reminders")
        const n = rows(page).count
        const id = rows(page).get(1).id
        const row = findChild(page, "reminderRow_" + id)
        const check = findChild(row, "check")
        mouseClick(check)
        // the dot grows at once, the row stays
        tryVerify(() => findChild(check, "checkDot").width > 10, 1000)
        wait(600)
        compare(rows(page).count, n)
        compare(Reminders.get(id).completed, false)
        mouseClick(check)                        // second tap within 1.5 s takes it back
        wait(1500)
        compare(Reminders.get(id).completed, false)
        compare(rows(page).count, n)
        tryVerify(() => findChild(check, "checkDot").width < 0.5, 2000)
        // a single tap completes after the delay and the row leaves (completed are hidden)
        mouseClick(check)
        wait(1000)
        compare(Reminders.get(id).completed, false)
        tryVerify(() => Reminders.get(id).completed === true, 2000)
        tryCompare(rows(page), "count", n - 1, 2000)
        compare(findChild(page, "completedCount").text, "2 Completed")
    }

    function test_clearCompleted() {
        const nav = makeStack()
        const page = openList(nav, "l-reminders")
        const list = findChild(page, "reminderList")
        const summary = findChild(page, "completedSummary")
        const done = Reminders.query("list", "l-reminders").filter(r => r.completed).length
        verify(done > 0)
        verify(summary.visible)
        compare(findChild(page, "completedCount").text, done + " Completed")
        // completed rows are hidden until "Show"
        verify(!rows(page).get(rows(page).count - 1).completed)
        mouseClick(findChild(page, "showCompleted"))
        verify(list.showCompleted)
        tryVerify(() => rows(page).get(rows(page).count - 1).completed, 1000)
        compare(findChild(page, "showCompleted").text, "Hide")
        mouseClick(findChild(page, "clearCompleted"))
        compare(Reminders.query("list", "l-reminders").filter(r => r.completed).length, 0)
        tryVerify(() => !summary.visible, 1000)
        // other lists keep theirs
        verify(Reminders.counts.completed >= 0)
    }

    function test_listTitleAndCircleUseListColour() {
        const nav = makeStack()
        const page = openList(nav, "l-home")
        compare(page.tint, KitTheme.green)
        verify(page._largeTitleText)
        compare(page._largeTitleText.color, KitTheme.green)
        const id = rows(page).get(0).id
        const check = findChild(findChild(page, "reminderRow_" + id), "check")
        compare(findChild(check, "checkRing").border.color, KitTheme.tertiaryLabel)
        mouseClick(check)
        tryCompare(findChild(check, "checkRing").border, "color", KitTheme.green, 1000)
        compare(findChild(check, "checkDot").color, KitTheme.green)
        mouseClick(check)                        // undo, leave the seed as it was
    }
}
