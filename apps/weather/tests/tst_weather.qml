import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Weather
import "../qml/Format.js" as Fmt
import "../qml/Sky.js" as Sky

// Behaviour of the Weather app against the mock provider (TESSERA_MOCK=1, pinned clock):
// four places - Lisbon (sunny afternoon), Reykjavik (snow), Singapore (storm at night),
// Oslo (rain at dusk).
TestCase {
    id: tc
    name: "Weather"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: appComp
        Item {
            width: 393
            height: 807
            property alias nav: nav
            property alias store: st
            WeatherStore { id: st }
            NavigationStack {
                id: nav
                anchors.fill: parent
                initialItem: Component { HomeView { store: st } }
            }
        }
    }

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function app() {
        const a = createTemporaryObject(appComp, tc)
        verify(a)
        wait(250)               // first polish pass; the mock provider answers after ~30 ms
        return a
    }
    function home(a) { return a.nav._pages[0] }
    function pageItem(a, i) { return home(a).pager.itemAtIndex(i) }
    function waitForResult(page, i) {
        tryVerify(() => { const r = findChild(page, "result" + i); return r !== null && r.visible }, 3000)
        return findChild(page, "result" + i)
    }
    function drag(from, to, steps) {
        mousePress(tc, from.x, from.y)
        for (let i = 1; i <= steps; ++i) {
            mouseMove(tc, from.x + (to.x - from.x) * i / steps, from.y + (to.y - from.y) * i / steps, 25)
        }
        mouseRelease(tc, to.x, to.y)
    }

    // ------------------------------------------------------------------ pure helpers

    function test_format_units() {
        compare(Fmt.temp(21.4, false), "21°")
        compare(Fmt.temp(21.4, true), "71°")
        compare(Fmt.temp(-0.2, false), "0°")           // never "-0"
        compare(Fmt.temp(undefined, false), "--°")
        compare(Fmt.speed(10, false), "10 km/h")
        compare(Fmt.speed(16, true), "10 mph")
        compare(Fmt.precip(0, false), "0.0 mm")
        compare(Fmt.precip(25.4, true), "1.00 in")
        compare(Fmt.precip(undefined, false), "--")
        compare(Fmt.distance(24, false), "24 km")
        compare(Fmt.pressure(1013.2, false), "1013 hPa")
        compare(Fmt.uvLabel(0.4), "Low")
        compare(Fmt.uvLabel(7), "High")
        compare(Fmt.uvLabel(12), "Extreme")
        verify(Math.abs(Fmt.dewPoint(20, 100) - 20) < 0.1)
        verify(Fmt.dewPoint(20, 50) < 10)
    }

    function test_format_times() {
        const t = Date.UTC(2026, 10, 30, 7, 5)           // a Monday, wall clock 07:05
        compare(Fmt.hhmm(t), "07:05")
        compare(Fmt.hourLabel(t), "07")
        compare(Fmt.dayName(t, t), "Today")
        compare(Fmt.dayName(t + 86400000, t), "Tue")
        compare(Fmt.ago(20000), "just now")
        compare(Fmt.ago(5 * 60000), "5 minutes ago")
        compare(Fmt.ago(3 * 3600000), "3 hours ago")
    }

    function test_sky_palette() {
        const day = Sky.colors("clear", 1, 1)
        const night = Sky.colors("clear", 0, 1)
        verify(day.top !== night.top)
        compare(day.glow, 0)
        const dusk = Sky.colors("clear", 0.5, 1)
        verify(dusk.glow > 0.9)                              // warm horizon at dawn and dusk
        verify(Sky.colors("heavyrain", 0.5, 1).glow < dusk.glow)
        verify(Sky.colors("clear", 1, 0.8).top !== day.top)  // dark mode dims
        compare(Sky.colors("no-such-kind", 1, 1).top, Sky.colors("cloudy", 1, 1).top)
        verify(Sky.tempColor(-30) === Sky.tempColor(-10))
        verify(Sky.tempColor(12) !== Sky.tempColor(28))
    }

    // ------------------------------------------------------------------ the pager

    function test_showsPlacesAndConditions() {
        const a = app()
        const h = home(a)
        compare(h.ids.length, 4)
        compare(findChild(h, "pageDots").children.length - 1 >= 4, true)   // Row + 4 dots (+ repeater)
        const lisbon = pageItem(a, 0)
        compare(findChild(lisbon, "currentTemp").text, "21°")
        compare(findChild(lisbon, "currentCondition").text, "Sunny")
        compare(findChild(lisbon, "highLow").text, "H:21°   L:14°")
        compare(findChild(lisbon, "cityName").text, "Lisbon")
        verify(findChild(lisbon, "sun").visible)             // sunny afternoon: the sun is out ...
        verify(!findChild(lisbon, "moon").visible)           // ... and the moon is not
        compare(findChild(lisbon, "attribution").text.indexOf("Sample data") === 0, true)
    }

    function test_swipeBetweenPlaces() {
        const a = app()
        const h = home(a)
        compare(h.pager.currentIndex, 0)
        drag(Qt.point(330, 300), Qt.point(60, 300), 12)
        tryCompare(h.pager, "currentIndex", 1, 3000)
        tryCompare(h.pager, "moving", false, 3000)
        compare(findChild(pageItem(a, 1), "currentCondition").text, "Snow")
        // Swipe back.
        drag(Qt.point(60, 300), Qt.point(330, 300), 12)
        tryCompare(h.pager, "currentIndex", 0, 3000)
        // Can't go before the first place.
        drag(Qt.point(60, 300), Qt.point(330, 300), 12)
        wait(300)
        compare(h.pager.currentIndex, 0)
    }

    function test_pageDotsJump() {
        const a = app()
        const h = home(a)
        mouseClick(findChild(h, "dot2"))
        tryCompare(h.pager, "currentIndex", 2, 3000)
        tryCompare(h.pager, "moving", false, 3000)
        const singapore = pageItem(a, 2)
        compare(findChild(singapore, "currentCondition").text, "Thunderstorm")
        verify(singapore.daylight < 0.05)                    // 22:00 there
        verify(findChild(singapore, "moon").visible === false)   // storm clouds hide the moon
        verify(findChild(singapore, "lightning").visible)
    }

    function test_nightAndDuskSky() {
        const a = app()
        const h = home(a)
        h.goTo(3)
        tryCompare(h.pager, "currentIndex", 3, 3000)
        tryVerify(() => pageItem(a, 3) !== null, 3000)
        const oslo = pageItem(a, 3)                          // 15:00, sunset 15:20
        verify(oslo.daylight > 0.3 && oslo.daylight < 0.95)
        compare(findChild(oslo, "currentCondition").text, "Light rain")
    }

    function test_hourlyStripAndSunEvents() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const card = findChild(lisbon, "hourlyCard")
        verify(card)
        const items = card.items
        compare(items[0].label, "Now")
        verify(items.length > 24)                            // 25 hours plus sunset
        const sun = items.filter(i => i.type === "sun")
        compare(sun.length >= 1, true)
        compare(sun[0].rising, false)                        // sunset 17:20 comes first
        compare(sun[0].label, "17:20")
        compare(findChild(lisbon, "hourlySummary").text, "Sunny skies expected.")
    }

    function test_tenDayForecast() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const daily = findChild(lisbon, "dailyCard")
        compare(daily.days.length, 10)
        compare(daily.title, "10-day forecast")
        verify(findChild(daily, "dayRow0"))
        verify(findChild(daily, "dayRow9"))
        verify(daily.lowest < daily.highest)
        const bar = findChild(findChild(daily, "dayRow0"), "rangeFill")
        verify(bar.width > 20 && bar.width < daily.width)
    }

    function test_detailTiles() {
        const a = app()
        const lisbon = pageItem(a, 0)
        for (const n of ["tileUv", "tileSun", "tileWind", "tilePrecip", "tileFeels", "tileHumidity", "tileVisibility", "tilePressure"])
            verify(findChild(lisbon, n), n)
        compare(findChild(lisbon, "tileSun").title, "Sunset")      // daytime: next event is the sunset
        compare(findChild(lisbon, "tileFeels").title, "Feels like")
        // The needle points to where the wind blows to.
        compare(findChild(lisbon, "windNeedle").rotation % 360, (lisbon.fc.current.windDir + 180) % 360)
    }

    function test_headerCollapsesOnScroll() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const scroll = lisbon.flickable
        compare(lisbon.collapse, 0)
        const big = findChild(lisbon, "cityName").font.pixelSize
        scroll.contentY = 400
        tryCompare(lisbon, "collapse", 1, 2000)
        verify(findChild(lisbon, "cityName").font.pixelSize < big)
        verify(findChild(lisbon, "currentTemp").opacity < 0.01)
        scroll.contentY = 0
        tryCompare(lisbon, "collapse", 0, 2000)
    }

    // ------------------------------------------------------------------ the places list

    function openPlaces(a) {
        mouseClick(findChild(home(a), "placesButton"))
        tryCompare(a.nav, "depth", 2, 3000)
        tryCompare(a.nav, "progress", 1, 3000)
        wait(100)
        return a.nav.currentPage
    }

    function test_placesListShowsCards() {
        const a = app()
        const page = openPlaces(a)
        const names = []
        for (let i = 0; i < 4; ++i)
            names.push(findChild(findChild(page, "place" + i), "cardName").text)
        compare(names.join(","), "Lisbon,Reykjavik,Singapore,Oslo")
        compare(findChild(findChild(page, "place2"), "cardTemp").text, "30°")
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
    }

    function test_selectingAPlaceShowsIt() {
        const a = app()
        const page = openPlaces(a)
        mouseClick(findChild(page, "place1"))
        tryCompare(a.nav, "depth", 1, 3000)
        tryCompare(home(a).pager, "currentIndex", 1, 3000)
    }

    function test_unitsSwitchEverywhere() {
        const a = app()
        const page = openPlaces(a)
        compare(a.store.imperial, false)
        mouseClick(findChild(findChild(page, "unitsControl"), "segment1"))
        compare(a.store.imperial, true)
        compare(findChild(findChild(page, "place0"), "cardTemp").text, "70°")
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
        compare(findChild(pageItem(a, 0), "currentTemp").text, "70°")
        const day = a.store.forecasts[a.store.locations[0].id].daily[0]
        compare(findChild(pageItem(a, 0), "highLow").text, "H:" + Fmt.temp(day.max, true) + "   L:" + Fmt.temp(day.min, true))
        compare(Fmt.temp(day.max, true) !== Fmt.temp(day.max, false), true)
    }

    function test_searchAndAddAPlace() {
        const a = app()
        const page = openPlaces(a)
        verify(!page.searchMode)
        const field = findChild(page, "searchInput")
        mouseClick(findChild(page, "searchField"))
        field.forceActiveFocus()
        keyClick("s")
        keyClick("y")
        compare(page.searchMode, true)
        tryCompare(a.store, "searchQuery", "sy", 2000)
        waitForResult(page, 0)
        compare(findChild(page, "result0").title, "Sydney")
        compare(findChild(page, "result0").subtitle, "New South Wales, Australia")
        compare(findChild(page, "placesList").visible, false)
        wait(100)
        mouseClick(findChild(page, "result0"))
        tryVerify(() => a.store.locations.length === 5, 2000)
        tryCompare(a.nav, "depth", 1, 3000)
        tryCompare(home(a).pager, "currentIndex", 4, 3000)
        tryVerify(() => a.store.forecasts[a.store.locations[4].id] !== undefined, 3000)
        const sydney = pageItem(a, 4)
        compare(findChild(sydney, "cityName").text, "Sydney")
        verify(sydney.daylight < 0.05)                             // 01:00 there: night
        verify(findChild(sydney, "moon").visible)
        verify(findChild(sydney, "sun").visible === false)
    }

    function test_searchWithoutMatchesAndTooShort() {
        const a = app()
        const page = openPlaces(a)
        const field = findChild(page, "searchInput")
        mouseClick(findChild(page, "searchField"))
        field.forceActiveFocus()
        keyClick("z")
        keyClick("q")
        keyClick("x")
        tryCompare(a.store, "searchQuery", "zqx", 2000)
        tryCompare(a.store, "searching", false, 3000)
        compare(findChild(page, "searchMessage").text, "No places match \"zqx\".")
        compare(findChild(page, "searchResults").visible, false)
        page.searchField.cancel()
        compare(page.searchMode, false)
        compare(findChild(page, "placesList").visible, true)
    }

    function test_alreadySavedPlaceIsNotDuplicated() {
        const a = app()
        const page = openPlaces(a)
        mouseClick(findChild(page, "searchField"))
        findChild(page, "searchInput").forceActiveFocus()
        keyClick("l")
        keyClick("i")
        keyClick("s")
        waitForResult(page, 0)
        compare(findChild(page, "result0").title, "Lisbon")
        compare(findChild(page, "result0").known, true)
        mouseClick(findChild(page, "result0"))
        compare(a.store.locations.length, 4)
        tryCompare(home(a).pager, "currentIndex", 0, 3000)
    }

    function test_swipeToRemoveAPlace() {
        const a = app()
        const page = openPlaces(a)
        const swipe = findChild(page, "placeSwipe3")
        verify(swipe)
        drag(Qt.point(300, 560), Qt.point(240, 560), 8)          // a partial drag reveals the action
        tryVerify(() => swipe.revealed > 20, 2000)
        verify(findChild(swipe, "swipeAction_remove"))
        swipe.trigger("remove")
        tryVerify(() => a.store.locations.length === 3, 2000)
        tryVerify(() => findChild(page, "place3") === null, 2000)
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
        tryVerify(() => home(a).ids.length === 3, 2000)
    }

    function test_longPressMovesToTop() {
        const a = app()
        const page = openPlaces(a)
        const card = findChild(findChild(page, "place2"), "cardName").parent
        mousePress(card, 40, 40)
        wait(900)
        mouseRelease(card, 40, 40)
        tryCompare(page.contextMenu, "presented", true, 2000)
        page.contextMenu.triggered(0)                            // "Move to top"
        tryVerify(() => a.store.locations[0].name === "Singapore", 1000)
        tryVerify(() => home(a).ids[0] === a.store.locations[0].id, 2000)
        page.contextMenu.dismiss()
    }

    function test_longPressRemoveFromMenu() {
        const a = app()
        const page = openPlaces(a)
        const card = findChild(findChild(page, "place0"), "cardName").parent
        mousePress(card, 40, 40)
        wait(900)
        mouseRelease(card, 40, 40)
        tryCompare(page.contextMenu, "presented", true, 2000)
        page.contextMenu.triggered(0)                            // first place: only "Remove"
        tryVerify(() => a.store.locations.length === 3, 1000)
        compare(a.store.locations[0].name, "Reykjavik")
        page.contextMenu.dismiss()
    }

    function test_emptyStateWhenNoPlaces() {
        const a = app()
        const all = a.store.locations.map(l => l.id)       // a snapshot: the live list shrinks while removing
        for (const id of all)
            a.store.removeLocation(id)
        tryVerify(() => home(a).ids.length === 0, 2000)
        compare(findChild(home(a), "emptyState").visible, true)
        compare(findChild(home(a), "bottomBar").visible, false)
        findChild(home(a), "emptyState").action()
        tryCompare(a.nav, "depth", 2, 3000)
    }
}
