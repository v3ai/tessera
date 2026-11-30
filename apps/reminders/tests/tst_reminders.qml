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
        compare(rows(page).count, Reminders.query("list", "l-trip").length)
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
        mouseClick(findChild(findChild(page, "reminderRow_" + id), "rowArea"), 300, 20)   // away from the checkbox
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

    function test_completedListShowsFinished() {
        const nav = makeStack()
        const page = openSmart(nav, "completed")
        compare(rows(page).count, Reminders.counts.completed)
        verify(rows(page).get(0).completed)
        compare(findChild(page, "addFooter").visible, false)
    }
}
