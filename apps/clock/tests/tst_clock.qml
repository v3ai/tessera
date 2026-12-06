import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Clock

// Behaviour tests: simulate touches, assert state. Warnings fail the test.
TestCase {
    id: tc
    name: "Clock"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component { id: mainComp; ClockContent { width: 393; height: 807 } }
    Component {
        id: stackComp
        NavigationStack { width: 393; height: 807 }
    }
    Component { id: worldComp; WorldClockPage { } }
    Component { id: alarmsComp; AlarmsPage { } }
    Component { id: swComp; StopwatchPage { } }
    Component { id: timersComp; TimersPage { } }
    Component { id: wheelComp; WheelPicker { width: 100; height: 200; model: ["a", "b", "c", "d", "e", "f", "g", "h"]; value: 5 } }

    function find(item, name) {
        if (item.objectName === name)
            return item
        const kids = item.children
        for (let i = 0; i < kids.length; ++i) {
            const r = find(kids[i], name)
            if (r)
                return r
        }
        // overlays are reparented away from where they are declared; search the data too
        return null
    }
    function findAll(item, prefix, out) {
        if (item.objectName && item.objectName.indexOf(prefix) === 0)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], prefix, out)
        return out
    }
    function page(comp) {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        nav.push(comp)
        wait(250)
        return nav.currentPage
    }
    function init() {
        KitSettings.darkOverride = -1
        AlarmManager.stopRinging()
        AlarmManager.clearEvents()
        ClockCore.saveStopwatch({})
    }
    // Let springs settle before the temporary objects go away (a destroyed running animation warns).
    function cleanup() { wait(300) }
    function drag(item, x0, y0, x1, y1) {
        mousePress(item, x0, y0)
        for (let i = 1; i <= 10; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / 10, y0 + (y1 - y0) * i / 10, 20)
        mouseRelease(item, x1, y1)
    }

    // ------------------------------------------------------------ wheel

    function test_wheelStartsOnValueAndFollowsDrag() {
        const w = createTemporaryObject(wheelComp, tc)
        wait(200)
        compare(w.value, 5)
        const before = KitHaptics.eventCount
        drag(w, 50, 100, 50, 20)          // finger up: later values
        tryVerify(() => w.value !== 5, 2000)
        verify(KitHaptics.eventCount > before, "haptic ticks while turning")
        wait(900)                         // let the fling settle
        const settled = w.value
        wait(200)
        compare(w.value, settled)
        w.setValue(1)
        compare(w.value, 1)
    }

    // ------------------------------------------------------------ world clock

    function test_worldClockListsCitiesAndShowsOffsets() {
        const p = page(worldComp)
        const rows = findAll(p, "cityRow_", [])
        verify(rows.length >= 5, "mock cities")
        const tokyo = find(p, "cityRow_Tokyo")
        verify(tokyo)
        compare(find(tokyo, "cityTime").text, "5:41")           // 20:41 UTC + 9 h, next day
        compare(find(tokyo, "cityDay").text, "Tomorrow, +8 h")  // against Berlin (+1)
        compare(find(find(p, "cityRow_London"), "cityDay").text, "Today, -1 h")
    }

    function test_cityTapSwitchesToAnalogFace() {
        const p = page(worldComp)
        const row = find(p, "cityRow_London")
        // The analog face exists only while it is shown (not built for the first screen).
        compare(find(row, "cityAnalog"), null)
        mouseClick(row, 120, 40)
        verify(find(row, "cityAnalog").visible)
        compare(find(row, "cityAnalog").width, 64)
        mouseClick(row, 120, 40)
        compare(find(row, "cityAnalog"), null)
    }

    function test_addCityThroughSearchAndRemoveInEditMode() {
        const p = page(worldComp)
        const start = p.cities.length
        mouseClick(find(p, "addCity"))
        const picker = find(p, "cityPicker")
        tryVerify(() => picker.presented, 1000)
        wait(600)
        picker.query = "zur"
        wait(100)
        compare(picker.matches.length, 1)
        compare(picker.matches[0].name, "Zurich")
        picker.picked(picker.matches[0])
        compare(p.cities.length, start + 1)
        picker.dismiss()
        wait(100)
        verify(find(p, "cityRow_Zurich"))

        // Edit mode reveals the remove buttons.
        mouseClick(find(p, "editCities"))
        compare(p.editing, true)
        wait(500)
        const rm = find(find(p, "cityRow_London"), "removeCity")
        verify(rm.visible)
        mouseClick(rm, 12, 12)
        compare(p.cities.length, start)
        wait(100)
        compare(find(p, "cityRow_London"), null)
        verify(find(p, "cityRow_Zurich"))
        p.removeCityAt(p.cities.length - 1)          // leave the mock list as it was
        p.addCity({ name: "London", zone: "Europe/London", country: "United Kingdom" })
        p.editing = false
        wait(900)
    }

    function test_pickerHidesNothingAndMarksChosenCities() {
        const p = page(worldComp)
        const picker = find(p, "cityPicker")
        picker.query = ""
        verify(picker.matches.length > 60)
        verify(picker.isChosen({ name: "Tokyo", zone: "Asia/Tokyo" }))
        verify(!picker.isChosen({ name: "Oslo", zone: "Europe/Oslo" }))
    }

    // ------------------------------------------------------------ alarms

    function test_alarmListShowsMockAlarmsAndNextAlarm() {
        const p = page(alarmsComp)
        verify(findAll(p, "alarmRow_", []).length >= 4)
        compare(find(p, "nextAlarmText").text, "Next alarm in 49 min")   // 22:30 Berlin, now 21:41
        const first = find(p, "alarmRow_a1")
        compare(find(first, "alarmTime").text, "6:45")
        compare(find(first, "alarmSubtitle").text, "Wake up, Weekdays")
    }

    function test_switchTogglesAlarm() {
        const p = page(alarmsComp)
        const row = find(p, "alarmRow_a4")
        verify(AlarmManager.alarm("a4").enabled)
        mouseClick(find(row, "alarmSwitch"))
        compare(AlarmManager.alarm("a4").enabled, false)
        mouseClick(find(row, "alarmSwitch"))
        compare(AlarmManager.alarm("a4").enabled, true)
    }

    function test_addAlarmWithEditorSheet() {
        const p = page(alarmsComp)
        const count = AlarmManager.alarms.length
        mouseClick(find(p, "addAlarm"))
        const ed = find(p, "alarmEditor")
        tryVerify(() => ed.presented, 1000)
        wait(600)
        const picker = find(ed, "editorPicker")
        picker.hour = 9
        picker.minute = 15
        picker.edited()
        mouseClick(find(ed, "dayChip1"))
        mouseClick(find(ed, "dayChip3"))
        compare(ed.days.length, 2)
        find(ed, "labelInput").text = "Standup"
        find(ed, "labelInput").textEdited()
        mouseClick(find(ed, "editorSave"))
        compare(AlarmManager.alarms.length, count + 1)
        let found = null
        for (const a of AlarmManager.alarms)
            if (a.label === "Standup")
                found = a
        verify(found)
        compare(found.hour, 9)
        compare(found.minute, 15)
        compare(found.days.length, 2)
        compare(found.enabled, true)
        wait(300)
        verify(find(p, "alarmRow_" + found.id))
        AlarmManager.removeAlarm(found.id)
        compare(AlarmManager.alarms.length, count)
        wait(900)
    }

    function test_editorWheelDragChangesTheTime() {
        const p = page(alarmsComp)
        const a = AlarmManager.alarm("a1")
        find(p, "alarmRow_a1").clicked()
        const ed = find(p, "alarmEditor")
        tryVerify(() => ed.presented, 1000)
        wait(700)
        compare(ed.hour, a.hour)
        const picker = find(ed, "editorPicker")
        const wheel = find(picker, "minuteWheel")
        compare(wheel.value, a.minute)
        const view = find(wheel, "wheelView")
        drag(view, 40, 100, 40, 60)
        wait(1500)
        verify(wheel.value !== a.minute, "minute wheel moved")
        compare(ed.minute, wheel.value)
        mouseClick(find(ed, "editorCancel"))
        wait(300)
        compare(AlarmManager.alarm("a1").minute, a.minute)    // cancel leaves the alarm alone
        wait(900)
    }

    function test_deleteFromEditor() {
        const id = AlarmManager.addAlarm({ hour: 3, minute: 3, days: [], label: "temp" })
        const p = page(alarmsComp)
        wait(100)
        find(p, "alarmRow_" + id).clicked()
        const ed = find(p, "alarmEditor")
        tryVerify(() => ed.presented, 1000)
        wait(600)
        mouseClick(find(ed, "deleteAlarm"))
        compare(AlarmManager.alarm(id).id, undefined)
        wait(900)
    }

    // ------------------------------------------------------------ ringing

    function test_ringOverlayShowsAndStops() {
        const w = createTemporaryObject(mainComp, tc)
        wait(300)
        const ov = find(w, "ringOverlay")
        compare(ov.visible, false)
        AlarmManager.ringAlarm("a1")
        compare(AlarmManager.ringing, true)
        tryVerify(() => ov.visible, 1000)
        compare(find(ov, "ringTitle").text, "Wake up")
        compare(find(ov, "ringTime").text, "6:45")
        verify(find(ov, "ringSnooze").visible)
        verify(AlarmManager.events.indexOf("sound:start") >= 0)
        verify(AlarmManager.events.indexOf("notify:Wake up") >= 0)
        mouseClick(find(ov, "ringStop"))
        compare(AlarmManager.ringing, false)
        tryVerify(() => !ov.visible, 2000)
        wait(300)
        verify(AlarmManager.events.indexOf("sound:stop") >= 0)
    }

    function test_snoozeSilencesUntilLater() {
        const w = createTemporaryObject(mainComp, tc)
        wait(300)
        const ov = find(w, "ringOverlay")
        AlarmManager.ringAlarm("a1")
        tryVerify(() => ov.visible, 1000)
        mouseClick(find(ov, "ringSnooze"))
        compare(AlarmManager.ringing, false)
        verify(AlarmManager.events.indexOf("snooze:a1") >= 0)
        // The snoozed ring comes back nine minutes later.
        AlarmManager.checkAt(AlarmManager.nowMs() + 9 * 60000 + 1000)
        compare(AlarmManager.ringing, true)
        AlarmManager.stopRinging()
        wait(900)
    }

    function test_launchTabsSwitch() {
        const w = createTemporaryObject(mainComp, tc)
        wait(300)
        const tabs = find(w, "tabs")
        compare(tabs.currentIndex, 0)
        mouseClick(find(tabs, "tab1"))
        compare(tabs.currentIndex, 1)
        verify(find(w, "alarmStack").visible)
        verify(!find(w, "worldStack").visible)
        mouseClick(find(tabs, "tab2"))
        verify(find(w, "stopwatchStack").visible)
        mouseClick(find(tabs, "tab3"))
        verify(find(w, "timerStack").visible)
        wait(900)
    }

    // ------------------------------------------------------------ stopwatch

    function test_stopwatchButtonsAreAccessible() {
        const p = page(swComp)
        const start = find(p, "startButton")
        compare(start.Accessible.role, Accessible.Button)
        compare(start.Accessible.name, start.text)
        verify(start.Accessible.name !== "")
        compare(find(p, "lapButton").Accessible.role, Accessible.Button)
    }

    function test_stopwatchRunsLapsStopsAndResets() {
        const p = page(swComp)
        const start = find(p, "startButton")
        const lapBtn = find(p, "lapButton")
        compare(lapBtn.enabled, false)
        mouseClick(start)
        compare(p.running, true)
        wait(350)
        verify(p.elapsed >= 300 && p.elapsed < 1500, "elapsed " + p.elapsed)
        mouseClick(lapBtn)
        compare(p.laps.length, 1)
        wait(250)
        mouseClick(lapBtn)
        compare(p.laps.length, 2)
        verify(find(p, "lapRow3"))                // the lap in progress
        verify(find(p, "lapRow1"))
        mouseClick(start)                         // stop
        compare(p.running, false)
        const frozen = p.elapsed
        wait(200)
        compare(p.elapsed, frozen)
        compare(find(p, "bigDigits").text.length, 8)
        mouseClick(lapBtn)                        // now it is Reset
        compare(p.elapsed, 0)
        compare(p.laps.length, 0)
        compare(find(p, "bigDigits").text, "00:00.00")
    }

    function test_stopwatchSwipeSwitchesToAnalogDial() {
        const p = page(swComp)
        const area = find(p, "faceArea")
        const pane = find(p, "dial")
        drag(area, 340, 100, 60, 100)
        tryVerify(() => pane.mapToItem(area, 0, 0).x < 120, 2000)
        drag(area, 60, 100, 340, 100)
        tryVerify(() => pane.mapToItem(area, 0, 0).x > 300, 2000)
    }

    // ------------------------------------------------------------ timers

    function test_timerCountsDownRingsAndNotifies() {
        const p = page(timersComp)
        const before = p.timers.length
        const id = p.startTimer(1200, "Eggs")
        compare(p.timers.length, before + 1)
        wait(300)
        verify(p.remainingOf(p.timers[0]) < 1000)
        compare(AlarmManager.ringing, false)
        tryVerify(() => AlarmManager.ringing, 3000)
        compare(AlarmManager.ring.kind, "timer")
        compare(AlarmManager.ring.title, "Eggs")
        verify(AlarmManager.events.indexOf("notify:Eggs") >= 0)
        compare(p.timers.length, before)         // finished timers leave the list
        AlarmManager.stopRinging()
    }

    function test_timerPauseResumeAndDelete() {
        const p = page(timersComp)
        const id = p.startTimer(60000, "Pasta")
        wait(250)
        const row = find(p, "timerRow_" + id)
        verify(row)
        mouseClick(find(row, "timerToggle"))      // pause
        const t = p.timers.find(x => x.id === id)
        compare(t.running, false)
        const rem = t.remaining
        verify(rem < 60000 && rem > 58000)
        wait(300)
        compare(p.timers.find(x => x.id === id).remaining, rem)
        p.resume(id)
        compare(p.timers.find(x => x.id === id).running, true)
        p.remove(id)
        compare(p.timers.find(x => x.id === id), undefined)
    }

    function test_timerWheelsSetTheDuration() {
        const p = page(timersComp)
        compare(p.pickedMs, 300000)               // 5 min
        find(p, "secondsWheel").setValue(30)
        compare(p.pickSeconds, 0)                 // setValue alone is not a user move...
        p.pickSeconds = 30
        compare(p.pickedMs, 330000)
        const before = p.timers.length
        mouseClick(find(p, "startTimer"))
        compare(p.timers.length, before + 1)
        compare(p.timers[0].total, 330000)
        p.remove(p.timers[0].id)
    }

    // ------------------------------------------------------------ stopwatch persistence
    function test_stopwatchSurvivesRecreation() {
        let p = page(swComp)
        p.start()
        wait(250)
        p.lap()
        wait(150)
        const lapsBefore = p.laps.length
        const started = p.startedAt
        // the page (and with it the app) goes away
        p.stack.destroy()
        wait(300)
        p = page(swComp)
        verify(p.running)
        compare(p.startedAt, started)
        compare(p.laps.length, lapsBefore)
        verify(p.elapsed >= 400)
        // stopped and reset states come back as well
        p.stop()
        const held = p.elapsed
        p.stack.destroy()
        wait(300)
        p = page(swComp)
        verify(!p.running)
        compare(p.elapsed, held)
        p.reset()
        p.stack.destroy()
        wait(300)
        p = page(swComp)
        compare(p.elapsed, 0)
        compare(p.laps.length, 0)
    }

    // ------------------------------------------------------------ tint and formats
    function test_timerFormat() {
        const p = page(timersComp)
        p.timers = [{ id: "f1", total: 300000, label: "A", running: false, endAt: 0, remaining: 299000 }]
        wait(50)
        compare(find(p, "timerRemaining").text, "4:59")
        p.timers = [{ id: "f2", total: 3900000, label: "B", running: false, endAt: 0, remaining: 3900000 }]
        wait(50)
        compare(find(p, "timerRemaining").text, "1:05:00")
        p.timers = [{ id: "f3", total: 60000, label: "C", running: false, endAt: 0, remaining: 7000 }]
        wait(50)
        compare(find(p, "timerRemaining").text, "0:07")
        p.timers = []
    }

    function test_tabSelectionUsesTint() {
        const w = createTemporaryObject(mainComp, tc)
        wait(300)
        const tabs = find(w, "tabs")
        mouseClick(find(tabs, "tab1"))
        compare(find(find(tabs, "tab1"), "tabTitle").color, KitTheme.orange)
        compare(find(find(tabs, "tab1"), "tabIcon").color, KitTheme.orange)
        compare(find(find(tabs, "tab0"), "tabTitle").color, KitTheme.gray)
        // bar buttons are orange too
        compare(find(w, "addAlarm").tint, KitTheme.orange)
        wait(900)
    }
}
