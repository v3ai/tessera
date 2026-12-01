import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Widgets

Item {
    id: top
    width: 393
    height: 851

    Column {
        ClockWidget { id: clock }
        BatteryWidget { id: battery }
        WeatherWidget { id: weather }
        CalendarWidget { id: calendar }
        WidgetFrame { id: medium; size: "medium" }
        WidgetFrame { id: large; size: "large" }
    }
    WidgetStack {
        id: stack
        x: 100; y: 100
        size: "small"
        widgetIds: ["weather", "calendar", "clock"]
    }
    WidgetGallery { id: gallery; anchors.fill: parent }
    SignalSpy { id: addSpy; target: gallery; signalName: "addRequested" }
    SignalSpy { id: pageSpy; target: stack; signalName: "pageTapped" }
    SignalSpy { id: tapSpy; target: medium; signalName: "tapped" }

    TestCase {
        name: "Widgets"
        when: windowShown

        function init() {
            ShellState.reset()
            WeatherData.resetMock()
            CalendarStore.provider = "mock"
            CalendarStore.reload()
        }

        function test_sizes() {
            // the home grid: 60 pt icons, 90 pt columns, 98 pt rows, 4 pt overhang per side
            compare(clock.width, 158)
            compare(clock.height, 158)
            compare(medium.width, 338)
            compare(medium.height, clock.height)
            compare(large.width, 338)
            compare(large.height, 354)
            verify(large.height > large.width)
            // two small widgets side by side are as wide as a medium one (22 pt gap)
            compare(medium.width, 2 * clock.width + 22)
            compare(WidgetCatalog.cells("small").cols, 2)
            compare(WidgetCatalog.cells("large").rows, 4)
            compare(WidgetCatalog.frameSize("large"), Qt.size(338, 354))
        }
        function test_sizesMatchHomeGrid() {
            // height = (rows - 1) x row pitch + icon; width = (cols - 1) x column pitch + icon + 2 x overhang
            for (const s of ["small", "medium", "large"]) {
                const c = WidgetCatalog.cells(s), f = WidgetCatalog.frameSize(s)
                compare(f.height, (c.rows - 1) * 98 + 60)
                compare(f.width, (c.cols - 1) * 90 + 68)
            }
        }
        function test_catalogEntriesHaveApps() {
            compare(WidgetCatalog.entry("clock").appId, "org.tessera.Clock")
            compare(WidgetCatalog.entry("battery").appId, "org.tessera.Settings")
            // mock mode: the mock apps are what is installed
            compare(WidgetCatalog.appFor("weather"), "org.tessera.mock.weather")
            compare(WidgetCatalog.appFor("calendar"), "org.tessera.mock.calendar")
            compare(WidgetCatalog.appFor("clock"), "org.tessera.mock.clock")
            compare(WidgetCatalog.appFor("battery"), "org.tessera.mock.settings")
            compare(WidgetCatalog.appFor("nope"), "")
            // a stack opens the app of the widget on top
            compare(WidgetCatalog.appFor("stack", stack), "org.tessera.mock.weather")
            compare(WidgetCatalog.appFor("stack", { widgetIds: ["weather", "calendar"], currentIndex: 1 }), "org.tessera.mock.calendar")
            // the stack's name is our own word
            compare(WidgetCatalog.entry("stack").name, "Stack")
        }
        function test_clock() {
            compare(findChild(clock, "widgetTime").text, Clock.time)
            verify(findChild(clock, "widgetAnalog").visible)
            clock.size = "medium"
            verify(findChild(clock, "widgetTime").visible)
            clock.size = "small"
        }
        function test_clockHands() {
            var a = findChild(clock, "widgetAnalog")
            // 10:30:00 fake time
            fuzzyCompare(a.minuteAngle, 180, 0.01)
            fuzzyCompare(a.hourAngle, 315, 0.01)
            a.utcOffsetMinutes = a.time.getTimezoneOffset() * -1 + 60
            fuzzyCompare(a.hourAngle, 345, 0.01)
            a.utcOffsetMinutes = NaN
        }
        // The tile is one Material (it masks itself to the continuous corners) with no offscreen
        // layer around it: a layer there re-rendered the whole tile on every frame a widget moved
        // (Home Screen page swipes). The stack keeps exactly one layer (its clipped viewport).
        function test_frameHasNoLayer() {
            function layers(item, stopAt) {
                let n = 0
                for (let it = item; it && it !== stopAt; it = it.parent)
                    if (it.layer.enabled) ++n
                return n
            }
            function findMaterial(item) {
                if (item.objectName === "widgetMaterial") return item
                for (let i = 0; i < item.children.length; ++i) {
                    const f = findMaterial(item.children[i])
                    if (f) return f
                }
                return null
            }
            for (const w of [clock, medium, large, battery, weather, calendar]) {
                const m = findMaterial(w)
                verify(m !== null, "widget tile material")
                compare(layers(m, w), 0)
                verify(!w.layer.enabled)
            }
            const sm = findMaterial(stack)
            verify(sm !== null)
            compare(layers(sm, stack), 0)
        }
        function test_pressScale() {
            mousePress(medium, 20, 20)
            tryVerify(function() { return medium.pressScale < 0.99 })
            mouseRelease(medium, 20, 20)
            compare(tapSpy.count, 1)
            tryVerify(function() { return medium.pressScale > 0.999 })
        }
        function test_batteryEntries() {
            compare(battery.entries[0].phone, true)
            verify(battery.entries.length > 1) // mock sample accessories
            compare(battery.levelColor({ level: 0.1, charging: false }), Theme.red)
            compare(battery.levelColor({ level: 0.1, charging: true }), Theme.green)
            battery.size = "medium"
            verify(findChild(battery, "batteryRing") !== null)
            battery.size = "small"
        }
        function test_batteryFollowsService() {
            var old = Battery.level
            Battery.level = 0.5
            compare(battery.entries[0].level, 0.5)
            Battery.level = old
        }
        function test_weatherMock() {
            compare(WeatherData.source, "mock")
            verify(WeatherData.available)
            compare(weather.hasData, true)
            compare(WeatherData.hourly.length, 24)
            compare(findChild(weather, "weatherTemp").text, WeatherData.display(WeatherData.temperature) + "°")
        }
        function test_weatherOpenMeteo() {
            var json = JSON.stringify({
                current: { time: "2026-06-01T10:30", temperature_2m: 12.4, weather_code: 63, is_day: 1 },
                hourly: { time: ["2026-06-01T09:00", "2026-06-01T10:00", "2026-06-01T11:00"],
                          temperature_2m: [11, 12, 13], weather_code: [3, 63, 95] },
                daily: { time: ["2026-06-01", "2026-06-02"], weather_code: [63, 0],
                         temperature_2m_max: [14, 18], temperature_2m_min: [8, 9] }
            })
            verify(WeatherData.applyOpenMeteo(json, "open-meteo"))
            compare(WeatherData.source, "open-meteo")
            compare(WeatherData.condition, "rain")
            compare(WeatherData.hourly.length, 2) // 09:00 is before the current hour
            compare(WeatherData.hourly[1].condition, "thunder")
            compare(WeatherData.daily[1].condition, "clear")
            compare(WeatherData.high, 14)
            verify(!WeatherData.applyOpenMeteo("{nope"))
            compare(WeatherData.conditionForCode(75), "snow")
            // never goes online in mock mode, nothing queued
            WeatherData.online = true
            WeatherData.refresh(true)
            verify(!WeatherData.refreshing)
            WeatherData.online = false
        }
        function test_weatherUnits() {
            WeatherData.fahrenheit = false
            compare(WeatherData.display(21), 21)
            WeatherData.fahrenheit = true
            compare(WeatherData.display(21), 70)
            WeatherData.fahrenheit = false
        }
        function test_calendarMock() {
            var next = calendar.next
            verify(next !== null)
            // fake time 10:30: the 09:00 standup is over, lunch is next
            compare(next.title, "Lunch with Maya")
            calendar.size = "medium"
            compare(findChild(calendar, "calendarList").visible, true)
            calendar.size = "small"
            compare(findChild(calendar, "calendarDay").text, "1")
        }
        function test_calendarIcs() {
            CalendarStore.provider = "ics"
            CalendarStore.sources = []
            CalendarStore.clear()
            var ics = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Board game\\, night\r\nDTSTART:20260601T193000\r\n" +
                      "DTEND:20260601T213000\r\nLOCATION:Alex's place\r\nRRULE:FREQ=WEEKLY;COUNT=3\r\nEND:VEVENT\r\n" +
                      "BEGIN:VEVENT\r\nSUMMARY:Holiday\r\nDTSTART;VALUE=DATE:20260602\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
            compare(CalendarStore.loadIcs(ics, "test"), 2)
            compare(calendar.upcoming.length, 2) // tonight and the all-day tomorrow; repeats are 8+ days out
            compare(calendar.upcoming[0].title, "Board game, night")
            compare(calendar.upcoming[0].location, "Alex's place")
            compare(calendar.upcoming[1].allDay, true)
            // weekly repeat falls on 8 June: outside the 7 day window
            var wk = CalendarStore.eventsBetween(new Date(2026, 5, 1), new Date(2026, 5, 30))
            compare(wk.length, 4)
            CalendarStore.provider = "mock"
        }
        function dragTo(item, x, y0, y1, release) {
            mousePress(item, x, y0)
            var n = 8
            for (var i = 1; i <= n; ++i)
                mouseMove(item, x, y0 + (y1 - y0) * i / n, 16)
            if (release !== false)
                mouseRelease(item, x, y1, Qt.LeftButton, Qt.NoModifier, 16)
        }
        function test_stackDrag() {
            compare(stack.currentIndex, 0)
            // drag up by 60 of 160 px: follows the finger 1:1
            dragTo(stack, 40, 80, 20, false)
            verify(stack.dragging)
            verify(stack.position > 0.2 && stack.position < 0.8)
            mouseRelease(stack, 40, 20)
            tryCompare(stack, "currentIndex", 1)
            tryVerify(function() { return Math.abs(stack.position - 1) < 0.01 }, 3000)
            // a drag the other way goes back
            dragTo(stack, 40, 20, 140)
            tryCompare(stack, "currentIndex", 0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_stackTap() {
            pageSpy.clear()
            mouseClick(stack, 40, 40)
            compare(pageSpy.count, 1)
            compare(pageSpy.signalArguments[0][0], "weather")
            stack.goTo(1)
            tryVerify(function() { return Math.abs(stack.position - 1) < 0.01 }, 3000)
            mouseClick(stack, 40, 40)
            compare(pageSpy.signalArguments[1][0], "calendar")
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_stackGestureActive() {
            verify(!stack.gestureActive)
            dragTo(stack, 40, 80, 40, false)
            verify(stack.gestureActive)
            mouseRelease(stack, 40, 40)
            tryVerify(function() { return !stack.gestureActive })
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function resetRotation() {
            stack.suggestedIndex = -1
            stack.rotateInterval = 0
            stack.manualHold = 0
            stack._lastRotate = -1e15
            stack._lastManual = -1e15
        }
        function test_stackSuggestion() {
            resetRotation()
            compare(stack.relevanceIndex(7), 0)   // weather in the morning
            compare(stack.relevanceIndex(12), 1)  // calendar mid-day
            compare(stack.relevanceIndex(19), 2)  // clock in the evening
            stack.visibleToUser = false
            stack.suggestedIndex = 2              // applied at once while nobody looks
            compare(stack.currentIndex, 2)
            stack.visibleToUser = true
            stack.suggestedIndex = 0              // visible: waits for the next appearance
            wait(100)
            compare(stack.currentIndex, 2)
            stack.visibleToUser = false
            stack.visibleToUser = true
            compare(stack.currentIndex, 0)
            stack.suggestedIndex = -1
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
            stack.rotateInterval = 15 * 60 * 1000
            stack.manualHold = 10 * 60 * 1000
        }
        function test_stackDoesNotRotateWhileVisible() {
            resetRotation()
            verify(stack.visibleToUser)
            stack.suggestedIndex = 1
            wait(200)
            compare(stack.currentIndex, 0)
            // rate limit: a rotation right after another one is skipped
            stack.rotateInterval = 15 * 60 * 1000
            stack.visibleToUser = false
            stack.visibleToUser = true
            compare(stack.currentIndex, 1)
            stack.suggestedIndex = 2
            stack.visibleToUser = false
            stack.visibleToUser = true
            compare(stack.currentIndex, 1)
            // manual paging holds rotation off
            tryVerify(function() { return Math.abs(stack.position - 1) < 0.01 }, 3000)
            resetRotation()
            stack.manualHold = 10 * 60 * 1000
            dragTo(stack, 40, 100, 20)            // the person pages: 1 -> 2
            tryCompare(stack, "currentIndex", 2)
            stack.suggestedIndex = 0
            stack.visibleToUser = false
            stack.visibleToUser = true
            compare(stack.currentIndex, 2)
            stack.suggestedIndex = -1
            resetRotation()
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
            stack.rotateInterval = 15 * 60 * 1000
            stack.manualHold = 10 * 60 * 1000
        }
        function test_stackRubberBand() {
            // dragging down on the first page barely moves it past the first page
            dragTo(stack, 40, 20, 140, false)
            verify(stack.position <= 0 && stack.position > -0.3, "rubber band " + stack.position)
            mouseRelease(stack, 40, 140)
            tryCompare(stack, "currentIndex", 0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_stackRubberBandsAtEnds() {
            // external driver (the home screen's touch layer): past the last page the
            // stack resists like a rubber band and springs back
            stack.goTo(2)
            tryVerify(function() { return Math.abs(stack.position - 2) < 0.01 }, 3000)
            stack.beginExternalDrag()
            verify(stack.gestureActive)
            stack.externalDragTo(-stack.height)            // a whole tile upwards
            verify(stack.position > 2 && stack.position < 2.5, "banded " + stack.position)
            stack.endExternalDrag(0)
            verify(!stack.gestureActive)
            compare(stack.currentIndex, 2)
            tryVerify(function() { return Math.abs(stack.position - 2) < 0.01 }, 3000)
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_stackFlickOnePage() {
            compare(stack.currentIndex, 0)
            const before = Haptics.eventCount
            stack.beginExternalDrag()
            stack.externalDragTo(-20)
            stack.endExternalDrag(-6000)                   // a very fast flick: still one page
            compare(stack.currentIndex, 1)
            compare(Haptics.lastEvent, "selection")
            verify(Haptics.eventCount > before)
            tryVerify(function() { return Math.abs(stack.position - 1) < 0.01 }, 3000)
            // the indicator shows while moving and lingers for a second
            verify(findChild(stack, "stackDots").opacity > 0.5)
            tryVerify(function() { return findChild(stack, "stackDots").opacity < 0.01 }, 3000)
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_stackNavigation() {
            stack.next()
            tryVerify(function() { return Math.abs(stack.position - 1) < 0.01 }, 3000)
            stack.goTo(99)
            compare(stack.currentIndex, 2)
            stack.goTo(0)
            tryVerify(function() { return Math.abs(stack.position) < 0.01 }, 3000)
        }
        function test_catalog() {
            compare(WidgetCatalog.list().length, 5)
            compare(WidgetCatalog.entry("nope"), null)
            compare(WidgetCatalog.sizes("weather").length, 3)
            var w = WidgetCatalog.create("clock", "medium", top, {})
            verify(w !== null)
            compare(w.size, "medium")
            w.destroy()
            compare(WidgetCatalog.create("nope", "small", top, {}), null)
            compare(WidgetCatalog.create("clock", "huge", top, {}), null)
        }
        function test_host() {
            var h = createTemporaryQmlObject('import QtQuick; import Tessera.Widgets; WidgetHost { widgetId: "calendar"; size: "large" }', top)
            verify(h.widget !== null)
            compare(h.width, h.widget.implicitWidth)
            compare(h.height, h.widget.implicitHeight)
            h.size = "small"
            compare(h.widget.size, "small")
            h.destroy()
        }
        function test_gallery() {
            verify(!gallery.visible)
            gallery.show()
            tryVerify(function() { return gallery.progress > 0.99 }, 3000)
            var list = findChild(gallery, "galleryList")
            verify(list.count >= 5)
            var prev = findChild(gallery, "galleryPreview_weather")
            verify(prev !== null)
            list.positionViewAtIndex(1, ListView.Beginning)
            // choose the large size, then add
            var chip = findChild(gallery, "gallerySize_weather_large")
            verify(chip !== null)
            tapChip(chip)
            tryCompare(prev, "size", "large")
            var add = findChild(gallery, "galleryAdd_weather")
            tapChip(add)
            compare(addSpy.count, 1)
            compare(addSpy.signalArguments[0][0], "weather")
            compare(addSpy.signalArguments[0][1], "large")
            tryVerify(function() { return gallery.progress < 0.01 }, 3000)
            tryVerify(function() { return !gallery.visible }, 3000)
        }
        function test_galleryDragClose() {
            gallery.show()
            tryVerify(function() { return gallery.progress > 0.99 }, 3000)
            var sheet = findChild(gallery, "gallerySheet")
            var y = sheet.y + 20
            dragTo(top, 100, y, y + 340, false)
            verify(gallery.progress < 0.8)
            mouseRelease(top, 100, y + 340)
            tryVerify(function() { return gallery.progress < 0.01 }, 3000)
            compare(gallery.open, false)
        }
        function tapChip(item) {
            var p = item.mapToItem(top, item.width / 2, item.height / 2)
            mouseClick(top, p.x, p.y)
        }
    }
}
