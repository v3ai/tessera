import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Calendar

// UI behaviour of the Calendar app against the deterministic mock data
// (Monday 2026-11-30 09:41 is "now"; see CalendarStore).
TestCase {
    id: tc
    name: "Calendar"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { CalendarPage { } }
        }
    }

    function init() { CalendarStore.load() }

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
    function findAll(item, name, out) {
        out = out || []
        if (item.objectName === name)
            out.push(item)
        const kids = item.children
        for (let i = 0; i < kids.length; ++i)
            findAll(kids[i], name, out)
        return out
    }
    function onScreen(item) {
        const p = item.mapToItem(tc, item.width / 2, item.height / 2)
        return p.x > 0 && p.x < tc.width && p.y > 0 && p.y < tc.height
    }
    function create() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(300)
        // The day and year views (not on screen at start) are built right after the first frame.
        tryVerify(() => findChild(nav, "yearView") !== null && findChild(nav, "dayView") !== null, 5000)
        return nav
    }
    // the on-screen cell of a date in the month grid
    function cellFor(nav, date) {
        const cells = findAll(nav, "dayDisc")        // one per cell: parent is the cell Item
        for (let i = 0; i < cells.length; ++i) {
            const c = cells[i].parent
            if (c.day.getFullYear() === date.getFullYear() && c.day.getMonth() === date.getMonth() && c.day.getDate() === date.getDate()
                && onScreen(c))
                return c
        }
        return null
    }
    function agendaCount(nav) {
        let n = 0
        const list = findChild(nav, "agendaList")
        const kids = findAll(list, "eventTitle")
        for (let i = 0; i < kids.length; ++i)
            if (kids[i].visible)
                ++n
        return n
    }

    function test_startsOnMonthWithTodaySelected() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        compare(page.mode, 1)
        compare(page.selected.getDate(), 30)
        compare(page.selected.getMonth(), 10)
        compare(findChild(nav, "monthTitle").text, "November")
        verify(findChild(nav, "agendaTitle").text.indexOf("Today") === 0)
        compare(agendaCount(nav), 7)            // 6 timed + 1 all-day
    }

    // Performance guard: the hidden year overview starts at this year without building every
    // year since 1970 (that cost ~450 ms and 150 MB at start).
    // Start-up guard: only the month view is part of the first frame.
    function test_firstFrameBuildsOnlyTheMonth() {
        KitSettings.restartStartup()
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        compare(findChild(nav, "yearView"), null)
        compare(findChild(nav, "dayView"), null)
        compare(findAll(nav, "miniTitle").length, 0)
        verify(findAll(nav, "dayDisc").length > 0)
        tryVerify(() => findChild(nav, "yearView") !== null, 5000)
    }

    function test_yearViewBuildsOnlyYearsNearToday() {
        const nav = create()
        // Not on screen at start: built in the background after the first frame.
        tryVerify(() => findAll(nav, "miniTitle").length > 0, 5000)
        const minis = findAll(nav, "miniTitle")
        verify(minis.length <= 6 * 12, "mini months built: " + minis.length)
        const years = {}
        for (let i = 0; i < minis.length; ++i)
            years[minis[i].parent.year] = true
        verify(years[2026], "this year is built: " + Object.keys(years).join(","))
        verify(!years[1990], "years far from today are not built")
    }

    function test_tapDaySelectsAndShowsItsAgenda() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        const cell = cellFor(nav, new Date(2026, 11, 2))        // Wed 2 Dec: dentist? no: yoga? (see mock)
        verify(cell)
        mouseClick(cell)
        compare(page.selected.getDate(), 2)
        compare(page.selected.getMonth(), 11)
        verify(findChild(nav, "agendaTitle").text.indexOf("2 December") > 0)
        verify(agendaCount(nav) >= 2)
        compare(page.mode, 1)                      // selecting does not zoom
    }

    function test_tapSelectedDayZoomsToDayAndBack() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        mouseClick(cellFor(nav, new Date(2026, 10, 30)))      // already selected
        compare(page.mode, 2)
        tryCompare(page, "level", 2, 3000)
        verify(findChild(nav, "dayTitle").text.indexOf("30 November") > 0)
        verify(findChild(nav, "nowLine").visible)
        mouseClick(findChild(nav, "levelBack"))
        compare(page.mode, 1)
        tryCompare(page, "level", 1, 3000)
        mouseClick(findChild(nav, "levelBack"))
        compare(page.mode, 0)
        tryCompare(page, "level", 0, 3000)
        verify(findChild(nav, "yearView").visible)
    }

    function test_yearTapZoomsIntoMonth() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        mouseClick(findChild(nav, "levelBack"))
        tryCompare(page, "level", 0, 3000)
        wait(100)
        const minis = findAll(nav, "miniArea").filter(function (m) { return m.parent.year === 2026 && m.parent.month === 8 && onScreen(m) })
        compare(minis.length, 1)                    // September 2026
        mouseClick(minis[0])
        compare(page.mode, 1)
        tryCompare(page, "level", 1, 3000)
        compare(page.selected.getMonth(), 8)
        compare(page.selected.getDate(), 1)
        compare(findChild(nav, "monthTitle").text, "September")
    }

    function test_todayButtonReturnsToToday() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        mouseClick(cellFor(nav, new Date(2026, 10, 12)))
        compare(page.selected.getDate(), 12)
        mouseClick(findChild(nav, "todayButton"))
        compare(page.selected.getDate(), 30)
        compare(page.selected.getMonth(), 10)
    }

    function test_swipingMonthsMovesSelection() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        const pager = findChild(nav, "monthPager")
        const y = pager.mapToItem(tc, 0, 200).y
        mousePress(tc, 330, y)
        for (let i = 1; i <= 10; ++i) {
            mouseMove(tc, 330 - i * 28, y, 20)
            wait(20)
        }
        mouseRelease(tc, 50, y)
        tryVerify(function () { return page.selected.getMonth() === 11 }, 3000)     // December (selects the 1st)
        tryVerify(function () { return findChild(nav, "monthTitle") && findAll(nav, "monthTitle").some(function (t) { return t.text === "December" && onScreen(t) }) }, 3000)
        compare(page.selected.getDate(), 1)
    }

    function test_eventDetailPushesAndPops() {
        const nav = create()
        const rows = findAll(nav, "eventTitle").filter(function (t) { return t.text === "Design review" })
        compare(rows.length, 1)
        mouseClick(rows[0])
        compare(nav.depth, 2)
        tryCompare(nav, "progress", 1, 3000)
        compare(findChild(nav, "detailTitle").text, "Design review")
        compare(findChild(nav, "detailAlert").value, "15 minutes before")
        compare(findChild(nav, "detailCalendar").value, "Work")
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
    }

    function test_createEventThroughEditor() {
        const nav = create()
        const before = CalendarStore.occurrencesFor(new Date(2026, 10, 30), 1)[0].length
        mouseClick(findChild(nav, "addButton"))
        wait(700)
        const editor = findChild(nav, "eventEditor")
        verify(editor.presented)
        findChild(nav, "titleField").text = "Sauna night"
        findChild(nav, "locationField").text = "Lakeside"
        // repeat weekly
        mouseClick(findChild(nav, "repeatRow"))
        wait(150)
        mouseClick(findChild(nav, "repeat_weekly"))
        wait(100)
        compare(editor.repeatKey, "weekly")
        // alert 30 min
        mouseClick(findChild(nav, "alertRow"))
        wait(150)
        mouseClick(findChild(nav, "alert_30"))
        wait(100)
        compare(editor.alertMin, 30)
        mouseClick(findChild(nav, "editorSave"))
        wait(200)
        const list = CalendarStore.occurrencesFor(new Date(2026, 10, 30), 1)[0]
        compare(list.length, before + 1)
        const made = list.filter(function (o) { return o.title === "Sauna night" })[0]
        verify(made)
        compare(made.location, "Lakeside")
        verify(made.recurring)
        compare(made.start.getHours(), 10)             // next whole hour after 09:41
        const data = CalendarStore.eventData(made.uid)
        compare(data.rrule, "FREQ=WEEKLY")
        compare(data.alert, 30)
        // recurs a week later
        compare(CalendarStore.occurrencesFor(new Date(2026, 11, 7), 1)[0].filter(function (o) { return o.title === "Sauna night" }).length, 1)
        tryCompare(editor, "presented", false, 3000)
    }

    function test_editStartMovesEndKeepingDuration() {
        const nav = create()
        mouseClick(findChild(nav, "addButton"))
        wait(700)
        const editor = findChild(nav, "eventEditor")
        const dur = editor.endDt.getTime() - editor.startDt.getTime()
        editor._setStart(new Date(2026, 11, 3, 15, 30))
        compare(editor.endDt.getTime() - editor.startDt.getTime(), dur)
        compare(editor.endDt.getHours(), 16)
        // All-day toggle hides the time wheels
        mouseClick(findChild(nav, "startTimePill"))
        tryCompare(findChild(nav, "startWheelHolder"), "height", 190, 3000)
        verify(findChild(nav, "hourWheel").visible)
        mouseClick(findChild(nav, "allDayRow"))
        compare(editor.allDay, true)
        tryVerify(() => !findChild(nav, "hourWheel").visible, 3000)
        // the time pills collapse on all-day
        tryCompare(findChild(nav, "startTimePill"), "visible", false, 3000)
        discard(nav, editor)
    }

    function test_wheelDragChangesTime() {
        const nav = create()
        mouseClick(findChild(nav, "addButton"))
        wait(700)
        const editor = findChild(nav, "eventEditor")
        mouseClick(findChild(nav, "startTimePill"))
        tryCompare(findChild(nav, "startWheelHolder"), "height", 190, 3000)
        const hour = findChild(nav, "hourWheel")
        const start = editor.startDt.getHours()
        const p = hour.mapToItem(tc, hour.width / 2, hour.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 8; ++i) {
            mouseMove(tc, p.x, p.y - i * 9, 90)
            wait(90)
        }
        mouseRelease(tc, p.x, p.y - 72)
        wait(700)
        verify(editor.startDt.getHours() !== start)
        discard(nav, editor)
    }

    // ------------------------------------------------------------ editor pills and validation
    // Cancel with changes asks first; confirm "Discard Changes".
    function discard(nav, editor) {
        mouseClick(findChild(nav, "editorCancel"))
        const sheet = findChild(nav, "discardSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(300)
        mouseClick(findChild(sheet, "action0"))
        tryCompare(editor, "presented", false, 3000)
    }
    // The Kit sheet springs up from below the window: wait until its header is on screen.
    function sheetUp(editor) { tryVerify(() => Math.abs(editor.position - editor.largeY) < 2, 3000) }
    function openEditor(nav) {
        mouseClick(findChild(nav, "addButton"))
        const editor = findChild(nav, "eventEditor")
        tryVerify(() => editor.presented, 2000)
        wait(600)
        return editor
    }

    function test_defaultStartNextHour() {
        const nav = create()
        const editor = openEditor(nav)
        // now is 09:41 on Monday 30 Nov: 10:00 - 11:00
        compare(editor.startDt.getDate(), 30)
        compare(editor.startDt.getHours(), 10)
        compare(editor.startDt.getMinutes(), 0)
        compare(editor.endDt.getTime() - editor.startDt.getTime(), 3600000)
        compare(findChild(findChild(nav, "startTimePill"), "pillText").text, Qt.formatTime(editor.startDt, Qt.locale().timeFormat(1)))
        // the title is focused for a new event and Add needs one
        tryVerify(() => findChild(findChild(nav, "titleField"), "fieldInput").activeFocus, 2000)
        compare(findChild(nav, "editorSave").enabled, false)
        keyClick("G")
        compare(findChild(nav, "editorSave").enabled, true)
        discard(nav, editor)
        // another day starts at 09:00
        editor.openNew(new Date(2026, 11, 3))
        compare(editor.startDt.getHours(), 9)
        sheetUp(editor)
        mouseClick(findChild(nav, "editorCancel"))      // no changes: closes at once
        tryCompare(editor, "presented", false, 3000)
    }

    function test_endBeforeStartDisablesAdd() {
        const nav = create()
        const editor = openEditor(nav)
        findChild(nav, "titleField").text = "Backwards"
        verify(findChild(nav, "editorSave").enabled)
        // pick the day before in the end pill's calendar
        mouseClick(findChild(nav, "endDatePill"))
        const holder = findChild(nav, "endCalendarHolder")
        tryVerify(() => Math.abs(holder.height - holder.openHeight) < 0.5, 3000)
        mouseClick(findChild(holder, "calDay_29"))
        compare(editor.endDt.getDate(), 29)
        verify(!editor.endOk)
        compare(findChild(nav, "editorSave").enabled, false)
        const endText = findChild(findChild(nav, "endDatePill"), "pillText")
        verify(endText.font.strikeout)
        compare(endText.color, KitTheme.red)
        verify(!findChild(findChild(nav, "startDatePill"), "pillText").font.strikeout)
        // fixing it re-enables Add
        mouseClick(findChild(holder, "calDay_30"))
        verify(editor.endOk)
        verify(findChild(nav, "editorSave").enabled)
        verify(!endText.font.strikeout)
        discard(nav, editor)
    }

    function test_datePillPicksDayKeepingTime() {
        const nav = create()
        const editor = openEditor(nav)
        mouseClick(findChild(nav, "startDatePill"))
        const holder = findChild(nav, "startCalendarHolder")
        tryVerify(() => Math.abs(holder.height - holder.openHeight) < 0.5, 3000)
        mouseClick(findChild(holder, "calNext"))
        compare(findChild(holder, "calMonthTitle").text.indexOf("December"), 0)
        mouseClick(findChild(holder, "calDay_4"))
        compare(editor.startDt.getMonth(), 11)
        compare(editor.startDt.getDate(), 4)
        compare(editor.startDt.getHours(), 10)
        compare(editor.endDt.getDate(), 4)                // the end follows
        discard(nav, editor)
    }

    function test_cancelWithChangesAsks() {
        const nav = create()
        const editor = openEditor(nav)
        findChild(nav, "titleField").text = "Draft"
        mouseClick(findChild(nav, "editorCancel"))
        const sheet = findChild(nav, "discardSheet")
        tryVerify(() => sheet.presented, 2000)
        verify(editor.presented)
        wait(300)
        // Keep Editing: still open with the text
        mouseClick(findChild(sheet, "cancel"))
        tryVerify(() => !sheet.presented, 2000)
        verify(editor.presented)
        compare(findChild(nav, "titleField").text, "Draft")
        // dragging the sheet down with changes brings it back and asks again
        editor.dismiss()
        tryVerify(() => sheet.presented, 2000)
        verify(editor.presented)
        wait(300)
        mouseClick(findChild(sheet, "action0"))
        tryCompare(editor, "presented", false, 3000)
        compare(CalendarStore.occurrencesFor(new Date(2026, 10, 30), 1)[0].filter(o => o.title === "Draft").length, 0)
    }

    function test_secondAlertSaved() {
        const nav = create()
        const editor = openEditor(nav)
        findChild(nav, "titleField").text = "Two alerts"
        verify(!findChild(nav, "alert2Row").visible)
        mouseClick(findChild(nav, "alertRow"))
        wait(150)
        mouseClick(findChild(nav, "alert_60"))
        wait(100)
        verify(findChild(nav, "alert2Row").visible)
        mouseClick(findChild(nav, "alert2Row"))
        wait(150)
        mouseClick(findChild(nav, "alert2_10"))
        wait(100)
        compare(editor.alert2Min, 10)
        // end repeat on a date
        mouseClick(findChild(nav, "repeatRow"))
        wait(150)
        mouseClick(findChild(nav, "repeat_weekly"))
        wait(100)
        mouseClick(findChild(nav, "endRepeatRow"))
        wait(150)
        mouseClick(findChild(nav, "endRepeat_date"))
        verify(editor.repeatEnd !== null)
        editor.repeatEnd = new Date(2026, 11, 21)
        mouseClick(findChild(nav, "editorSave"))
        tryCompare(editor, "presented", false, 3000)
        const made = CalendarStore.occurrencesFor(new Date(2026, 10, 30), 1)[0].filter(o => o.title === "Two alerts")[0]
        verify(made)
        const data = CalendarStore.eventData(made.uid)
        compare(data.alert, 60)
        compare(data.alert2, 10)
        compare(data.rrule, "FREQ=WEEKLY;UNTIL=20261221")
        // weekly until the 21st: Mondays 30 Nov, 7, 14, 21 Dec; not the 28th
        compare(CalendarStore.occurrencesFor(new Date(2026, 11, 21), 1)[0].filter(o => o.title === "Two alerts").length, 1)
        compare(CalendarStore.occurrencesFor(new Date(2026, 11, 28), 1)[0].filter(o => o.title === "Two alerts").length, 0)
        // reopening shows both alerts and the end date
        editor.openEdit(made.uid)
        compare(editor.alert2Min, 10)
        compare(editor.repeatEnd.getDate(), 21)
        compare(findChild(nav, "editorSave").text, "Done")
        sheetUp(editor)
        mouseClick(findChild(nav, "editorCancel"))
        tryCompare(editor, "presented", false, 3000)
    }

    function test_swipeDeleteRemovesEvent() {
        const nav = create()
        const before = agendaCount(nav)
        const swipe = findChild(nav, "agendaItem_mock-3@tessera@2026-11-30T12:30:00")
        verify(swipe)
        swipe.trigger("delete")
        wait(200)
        compare(agendaCount(nav), before - 1)
        compare(CalendarStore.eventData("mock-3@tessera").uid, undefined)
    }

    function test_deleteRecurringAsksWhichOnes() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        // Stand-up repeats on weekdays
        const swipe = findChild(nav, "agendaItem_mock-1@tessera@2026-11-30T09:30:00")
        verify(swipe)
        swipe.trigger("delete")
        const sheet = findChild(nav, "recurringDelete")
        verify(sheet.presented)
        wait(700)
        mouseClick(findChild(sheet, "action0"))              // this event only
        wait(200)
        compare(CalendarStore.occurrencesFor(new Date(2026, 10, 30), 1)[0].filter(function (o) { return o.title === "Stand-up" }).length, 0)
        compare(CalendarStore.occurrencesFor(new Date(2026, 11, 1), 1)[0].filter(function (o) { return o.title === "Stand-up" }).length, 1)
    }

    function test_hidingACalendarRemovesItsEvents() {
        const nav = create()
        compare(agendaCount(nav), 7)
        mouseClick(findChild(nav, "calendarsButton"))
        wait(700)
        mouseClick(findChild(nav, "calRow_work"))
        wait(200)
        compare(agendaCount(nav), 4)            // Work: stand-up, design review, release planning removed
        mouseClick(findChild(nav, "calRow_work"))
        wait(200)
        compare(agendaCount(nav), 7)
    }

    function test_dayViewPagesWithWeekStrip() {
        const nav = create()
        const page = findChild(nav, "calendarPage")
        mouseClick(cellFor(nav, new Date(2026, 10, 30)))
        tryCompare(page, "level", 2, 3000)
        const day3 = findChild(nav, "weekDay_3")
        verify(day3)
        mouseClick(day3)
        compare(page.selected.getDate(), 3)
        compare(page.selected.getMonth(), 11)
        tryVerify(function () { return findChild(nav, "dayTitle").text.indexOf("3 December") > 0 }, 3000)
        // timeline shows that day's events (Thursday: stand-up, yoga, climbing, quarterly demo, soccer ...)
        tryVerify(function () { return findAll(nav, "eventBlock").filter(onScreen).length >= 3 }, 3000)
    }

    // ------------------------------------------------------------ day view: all-day area, now line
    function openToday(nav) {
        const page = findChild(nav, "calendarPage")
        mouseClick(cellFor(nav, new Date(2026, 10, 30)))
        tryCompare(page, "level", 2, 3000)
        wait(300)
        return page
    }
    // the DayTimeline of the selected day (the pager's current item)
    function currentTimeline(nav) {
        return findChild(nav, "dayPager").currentItem
    }

    function test_allDayVisibleWhenScrolled() {
        const nav = create()
        openToday(nav)
        const tl = currentTimeline(nav)
        verify(tl)
        // opened scrolled into the morning (now 09:41 minus 1.5 h), far below midnight
        verify(tl.timeline.contentY > 6 * tl.hourHeight)
        const chips = findAll(tl, "allDayChip")
        compare(chips.length, 1)
        verify(chips[0].visible)
        // pinned above the hours: inside the viewport and above the timeline
        const p = chips[0].mapToItem(tl, 0, 0)
        verify(p.y >= 0 && p.y + chips[0].height <= tl.timeline.y + 0.5)
        verify(onScreen(chips[0]))
        // scrolling the hours does not move it
        tl.timeline.contentY = 0
        wait(50)
        compare(chips[0].mapToItem(tl, 0, 0).y, p.y)
        tl.timeline.contentY = 14 * tl.hourHeight
        wait(50)
        compare(chips[0].mapToItem(tl, 0, 0).y, p.y)
    }

    function test_nowLabelHidesHourLabel() {
        const nav = create()
        openToday(nav)
        const tl = currentTimeline(nav)
        const label = findChild(tl, "nowLabel")
        verify(label.visible)
        compare(label.color, KitTheme.red)
        verify(label.text.indexOf("9:41") >= 0)
        const hour = (h) => findAll(tl, "hourLabel").filter(l => l.hour === h)[0]
        // 09:41 is 17.7 pt above 10:00: both labels show
        verify(hour(10).visible)
        verify(hour(9).visible)
        // 09:55 is closer than 12 pt to 10:00: the current time replaces that label
        CalendarStore.setNow(new Date(2026, 10, 30, 9, 55))
        tryVerify(() => !hour(10).visible, 1000)
        verify(hour(9).visible)
        verify(findChild(tl, "nowLabel").text.indexOf("9:55") >= 0)
        CalendarStore.setNow(new Date(2026, 10, 30, 9, 41))
        tryVerify(() => hour(10).visible, 1000)
    }

    function test_allDayAreaCollapsesExtraChips() {
        const nav = create()
        const page = openToday(nav)
        const tl = currentTimeline(nav)
        const h1 = tl.allDayTarget
        // two more all-day events today: still two rows, plus a "+1 more" toggle
        CalendarStore.saveEvent({ title: "Extra one", allDay: true, start: new Date(2026, 10, 30), end: new Date(2026, 11, 1) })
        CalendarStore.saveEvent({ title: "Extra two", allDay: true, start: new Date(2026, 10, 30), end: new Date(2026, 11, 1) })
        tryCompare(tl.allDayOccs, "length", 3, 2000)
        compare(findAll(tl, "allDayChip").filter(c => c.visible).length, 2)
        const more = findChild(tl, "allDayMore")
        verify(more.visible)
        verify(tl.allDayTarget > h1)
        tryVerify(() => Math.abs(tl.allDayH - tl.allDayTarget) < 0.5, 2000)
        mouseClick(more)
        tryVerify(() => findAll(tl, "allDayChip").filter(c => c.visible).length === 3, 1000)
        tryVerify(() => Math.abs(tl.allDayH - tl.allDayTarget) < 0.5, 2000)
    }

    function test_initialScrollFirstEventOnOtherDays() {
        const nav = create()
        const page = openToday(nav)
        const dv = findChild(nav, "dayView")
        page.selected = new Date(2026, 11, 3)
        dv.resetScroll()
        // first timed event on Thu 3 Dec minus 30 min
        const occs = CalendarStore.occurrencesFor(new Date(2026, 11, 3), 1)[0].filter(o => !o.allDay)
        let first = 24 * 60
        for (const o of occs)
            first = Math.min(first, o.start.getHours() * 60 + o.start.getMinutes())
        compare(dv.scrollY, Math.max(0, (first - 30) / 60 * dv.hourHeight))
    }
}
