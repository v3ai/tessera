import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitPickers"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.darkOverride = -1
        KitSettings.reduceMotionOverride = 0
        KitHaptics.reset()
    }
    function cleanup() {
        KitSettings.reduceMotionOverride = -1
    }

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
    function drag(item, x, y0, y1, steps, delay) {
        mousePress(item, x, y0)
        for (let i = 1; i <= steps; ++i)
            mouseMove(item, x, y0 + (y1 - y0) * i / steps, delay)
        mouseRelease(item, x, y1, Qt.LeftButton, Qt.NoModifier, delay)
    }
    // A drag that rests before lifting, so the release carries no velocity.
    function placeDrag(item, x, y0, y1, steps) {
        mousePress(item, x, y0)
        for (let i = 1; i <= steps; ++i)
            mouseMove(item, x, y0 + (y1 - y0) * i / steps, 30)
        mouseMove(item, x, y1, 150)
        mouseRelease(item, x, y1)
    }

    // ------------------------------------------------------------------ wheel picker
    Component {
        id: wheelComp
        Item {
            width: 393
            height: 400
            property alias picker: wp
            property var settledLog: []
            property var movedLog: []
            KitWheelPicker {
                id: wp
                objectName: "wheel"
                y: 92
                width: 393
                height: 216
                onSettled: (c, i) => parent.settledLog = parent.settledLog.concat([[c, i]])
                onMoved: (c, i) => parent.movedLog = parent.movedLog.concat([[c, i]])
            }
        }
    }
    function makeWheel(columns) {
        const h = createTemporaryObject(wheelComp, tc)
        h.picker.columns = columns
        wait(50)
        return h
    }
    function minutes(index) {
        return { count: 60, wrap: true, labelAt: (i) => String(i).padStart(2, "0"), index: index }
    }

    function test_wheelFlickSettlesOnRow() {
        const h = makeWheel([minutes(10)])
        const col = h.picker.columnItem(0)
        drag(h, 196, 260, 140, 4, 10)            // fast upward flick
        verify(col.moving)
        tryVerify(() => h.settledLog.length === 1, 5000)
        const rows = col.offset / 32
        verify(Math.abs(rows - Math.round(rows)) < 0.01, "on a row: " + col.offset)
        verify(h.picker.currentIndexes[0] > 13, "flicked past the drag: " + h.picker.currentIndexes[0])
        compare(h.settledLog[0][1], h.picker.currentIndexes[0])
        compare(KitHaptics.lastEvent, "selection")
    }

    function test_wheelTapRowSelects() {
        const h = makeWheel([{ model: ["a", "b", "c", "d", "e", "f", "g"], index: 1 }])
        // the band is centred at y 92 + 108 = 200; two rows below sits about 62 pt lower
        mouseClick(h, 196, 200 + 62)
        tryVerify(() => h.settledLog.length === 1, 3000)
        compare(h.picker.currentIndexes[0], 3)
        compare(h.settledLog[0], [0, 3])
    }

    function test_wheelWrapsBothWays() {
        const h = makeWheel([minutes(59)])
        compare(h.picker.currentIndexes[0], 59)
        placeDrag(h, 196, 200, 168, 8)           // one row up: 59 -> 00
        tryVerify(() => h.settledLog.length === 1, 3000)
        compare(h.picker.currentIndexes[0], 0)
        placeDrag(h, 196, 200, 264, 12)          // two rows down: 00 -> 58
        tryVerify(() => h.settledLog.length === 2, 3000)
        compare(h.picker.currentIndexes[0], 58)
        h.picker.setIndex(0, 1, false)            // programmatic: shortest way, silent
        compare(h.picker.currentIndexes[0], 1)
        compare(h.settledLog.length, 2)
    }

    function test_wheelEndsRubberBand() {
        const h = makeWheel([{ model: ["0", "1", "2", "3", "4"], index: 3 }])
        const col = h.picker.columnItem(0)
        mousePress(h, 196, 300)
        for (let i = 1; i <= 10; ++i)
            mouseMove(h, 196, 300 - 25 * i, 20)
        // 250 pt of finger travel from row 3: the raw offset passes the end, the drawn one resists
        verify(col.offset > 4 * 32 + 50)
        verify(col.displayOffset - 4 * 32 < col.offset - 4 * 32 - 20, "rubber band " + col.displayOffset)
        mouseRelease(h, 196, 50, Qt.LeftButton, Qt.NoModifier, 200)
        tryVerify(() => h.settledLog.length === 1, 3000)
        compare(h.picker.currentIndexes[0], 4)
        verify(Math.abs(col.offset - 4 * 32) < 0.05)
    }

    function test_wheelHapticPerRow() {
        const h = makeWheel([minutes(20)])
        mousePress(h, 196, 300)
        for (let i = 1; i <= 24; ++i)
            mouseMove(h, 196, 300 - 4 * i, 25)   // 96 pt = 3 rows, slowly
        mouseMove(h, 196, 204, 300)              // rest so the release has no velocity
        mouseRelease(h, 196, 204)
        tryVerify(() => h.settledLog.length === 1, 3000)
        compare(h.picker.currentIndexes[0], 23)
        compare(KitHaptics.eventCount, 3)
        compare(h.movedLog.length, 3)
    }

    function test_wheelDisabledRowSkipped() {
        const h = makeWheel([{ model: ["0", "1", "2", "3", "4", "5"], index: 1 }])
        h.picker.isEnabled = (c, i) => i !== 3
        mouseClick(h, 196, 200 + 62)              // tap row 3 (disabled)
        tryVerify(() => h.settledLog.length === 1, 3000)
        verify(h.picker.currentIndexes[0] === 2 || h.picker.currentIndexes[0] === 4,
               "skipped to " + h.picker.currentIndexes[0])
    }

    function test_wheelTouchCatchesMotion() {
        const h = makeWheel([minutes(0)])
        const col = h.picker.columnItem(0)
        drag(h, 196, 300, 150, 4, 10)
        wait(60)
        verify(col.moving)
        mousePress(h, 196, 200)
        const caught = col.offset
        wait(100)
        compare(col.offset, caught)              // stopped under the finger
        mouseRelease(h, 196, 200)
        tryVerify(() => !col.moving, 3000)
        verify(Math.abs(col.offset / 32 - Math.round(col.offset / 32)) < 0.01)
    }

    // ------------------------------------------------------------------ date picker
    Component {
        id: dateHost
        Item {
            width: 393
            height: 807
            property alias picker: dp
            property int edits: 0
            property int commits: 0
            DatePicker {
                id: dp
                objectName: "datePicker"
                x: 16
                y: 100
                width: 361
                date: new Date(2025, 5, 14, 9, 30)
                today: new Date(2025, 5, 10)
                onEdited: parent.edits++
                onCommitted: parent.commits++
            }
        }
    }
    function makeDate(props) {
        const h = createTemporaryObject(dateHost, tc)
        for (const k in props)
            h.picker[k] = props[k]
        wait(80)
        return h
    }
    function test_datePickerWheelsDateOrderFromLocale() {
        const de = makeDate({ mode: "date", style: "wheels", locale: Qt.locale("de_DE") })
        compare(de.picker.columnKinds, ["day", "month", "year"])
        const us = makeDate({ mode: "date", style: "wheels", locale: Qt.locale("en_US") })
        compare(us.picker.columnKinds, ["month", "day", "year"])
        compare(us.picker.wheels.currentIndexes, [5, 13, 2025 - 1900])
        verify(!us.picker.use24h)
        compare(makeDate({ mode: "time", style: "wheels", locale: Qt.locale("de_DE") }).picker.columnKinds, ["hour", "minute"])
        compare(makeDate({ mode: "time", style: "wheels", locale: Qt.locale("en_US") }).picker.columnKinds, ["hour", "minute", "ampm"])
    }
    function test_datePickerMinuteInterval() {
        const h = makeDate({ mode: "time", style: "wheels", minuteInterval: 15, use24h: true })
        compare(h.picker.wheels.columnItem(1).count, 4)
        compare(h.picker.wheels.currentIndexes, [9, 2])        // 09:30
        h.picker.minuteInterval = 7                             // not a divisor of 60: 1
        compare(h.picker.wheels.columnItem(1).count, 60)
    }
    function test_datePickerClampsToMaximum() {
        const h = makeDate({ mode: "date", style: "wheels", locale: Qt.locale("en_US"),
                             maximumDate: new Date(2025, 5, 15, 23, 59) })
        h.picker.date = new Date(2025, 6, 2)
        compare(h.picker.date.getMonth(), 5)
        compare(h.picker.date.getDate(), 15)
        h.picker.date = new Date(2025, 5, 14)
        tryVerify(() => h.picker.wheels.currentIndexes[1] === 13, 2000)
        // tap two rows below the band in the day column: the 16th is out of range
        const col = h.picker.wheels.columnItem(1)
        const p = col.mapToItem(h, col.width / 2, 108 + 62)
        mouseClick(h, p.x, p.y)
        tryVerify(() => h.commits >= 1 && !col.moving, 3000)
        compare(h.picker.date.getDate(), 15)
        compare(h.picker.wheels.currentIndexes[1], 14)
    }
    function test_calendarSwipePagesMonth() {
        const h = makeDate({ mode: "date", style: "inline" })
        const cal = find(h.picker, "dateCalendar")
        compare(cal.month, 5)
        const g = find(cal, "calendarGrid")
        const p = g.mapToItem(h, g.width - 30, 60)
        mousePress(h, p.x, p.y)
        for (let i = 1; i <= 10; ++i)
            mouseMove(h, p.x - 20 * i, p.y, 16)
        mouseRelease(h, p.x - 200, p.y)
        tryCompare(cal, "month", 6, 3000)
        compare(cal.year, 2025)
        compare(h.picker.date.getMonth(), 5)            // paging does not change the value
        mouseClick(find(cal, "calendarPrev"))
        tryCompare(cal, "month", 5, 3000)
    }
    function test_calendarTapDayCommits() {
        const h = makeDate({ mode: "date", style: "inline" })
        const day = find(h.picker, "day20")
        mouseClick(day)
        compare(h.picker.date.getDate(), 20)
        compare(h.picker.date.getHours(), 9)            // time of day kept
        compare(h.commits, 1)
        compare(KitHaptics.lastEvent, "selection")
    }
    function test_compactPillOpensAndTapOutsideCommits() {
        const h = makeDate({ mode: "date", style: "automatic" })
        compare(h.picker.effectiveStyle, "compact")
        const pill = find(h.picker, "datePill")
        mouseClick(pill)
        verify(h.picker.editorOpen)
        const pop = h.picker.popover
        wait(400)
        const card = find(pop, "popoverCard")
        verify(card.mapToItem(h, 0, 0).y >= pill.mapToItem(h, 0, 0).y + pill.height, "below the pill")
        mouseClick(find(pop, "day21"))
        compare(h.picker.date.getDate(), 21)
        compare(h.commits, 0)                            // live edit, not committed yet
        mouseClick(h, 200, 760)                          // outside
        tryVerify(() => !h.picker.editorOpen, 3000)
        compare(h.commits, 1)
    }
    function test_countdownMinimumOneMinute() {
        const h = makeDate({ mode: "countdown", countdownDuration: 60 })
        compare(h.picker.effectiveStyle, "wheels")
        tryVerify(() => String(h.picker.wheels.currentIndexes) === "0,1", 2000)
        const col = h.picker.wheels.columnItem(1)
        const p = col.mapToItem(h, col.width / 2, 108)
        placeDrag(h, p.x, p.y, p.y + 32, 8)               // 1 min -> 0 min
        tryVerify(() => h.commits >= 1 && !col.moving, 3000)
        compare(h.picker.countdownDuration, 60)
        tryCompare(h.picker.wheels.currentIndexes, 1, 1, 2000)
        h.picker.countdownDuration = 0
        compare(h.picker.countdownDuration, 60)
    }

    Component {
        id: timeRowHost
        Flickable {
            width: 393
            height: 400
            contentHeight: col.height
            property alias row: tr
            property var committedDate: null
            Column {
                id: col
                width: parent.width
                Rectangle { width: parent.width; height: 300; color: "transparent" }
                TimeRow {
                    id: tr
                    date: new Date(2025, 5, 14, 9, 30)
                    use24h: true
                    onCommitted: (d) => parent.parent.parent.committedDate = d
                }
                Rectangle { objectName: "below"; width: parent.width; height: 300; color: "transparent" }
            }
        }
    }
    function test_timeRowExpandsAndScrollsIntoView() {
        const f = createTemporaryObject(timeRowHost, tc)
        wait(50)
        compare(f.row.height, 44)
        const below = find(f, "below")
        const y0 = below.y
        mouseClick(find(f.row, "timePill"))
        verify(f.row.expanded)
        tryVerify(() => Math.abs(f.row.height - (44 + 224)) < 1, 3000)
        verify(below.y > y0 + 200)
        verify(f.contentY > 100, "scrolled to keep the wheels visible: " + f.contentY)
        // pick 10 minutes later on the minute wheel
        const wheels = find(f.row, "inlineTimeWheels")
        const mc = wheels.columnItem(1)
        const p = mc.mapToItem(f, mc.width / 2, 108)
        placeDrag(f, p.x, p.y, p.y - 32, 8)
        tryVerify(() => f.committedDate !== null, 3000)
        compare(f.committedDate.getMinutes(), 31)
        mouseClick(find(f.row, "timePill"))
        verify(!f.row.expanded)
        tryCompare(f.row, "height", 44, 3000)
    }

    function test_wheelColumnsIndependentWithUnits() {
        const h = makeWheel([{ count: 24, labelAt: (i) => String(i), unit: "hours", alignment: "right", index: 2 },
                             { count: 60, labelAt: (i) => String(i), unit: "min", alignment: "left", index: 30 }])
        compare(h.picker.currentIndexes, [2, 30])
        const c0 = h.picker.columnItem(0), c1 = h.picker.columnItem(1)
        verify(c0.width > 0 && c1.width > 0)
        verify(c0.x + c0.width <= c1.x + 0.5)
        h.picker.setIndex(1, 45, true)
        tryVerify(() => h.picker.currentIndexes[1] === 45, 2000)
        compare(h.picker.currentIndexes[0], 2)
        compare(h.settledLog.length, 0)          // programmatic: no settled signal
    }
}
