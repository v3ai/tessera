import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Weather
import "../qml/Format.js" as Fmt
import "../qml/Sky.js" as Sky
import "../qml/Glyphs.js" as Glyphs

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
        // The detail tiles (below the fold) are built right after the first frame.
        tryVerify(() => {
            const p = pageItem(a, 0)
            const t = p ? findChild(p, "detailTiles") : null
            return !p || (t !== null && t.height > 0)
        }, 5000)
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

    // Performance guard: the neighbour page is kept ready, but its sky (Reykjavik's snow) does
    // not animate while it is off screen; it starts moving as soon as it slides in.
    function test_offScreenSkyIsPaused() {
        const a = app()
        const h = home(a)
        tryVerify(() => pageItem(a, 1) !== null && findChild(pageItem(a, 1), "sky") !== null, 3000)
        const lisbonSky = findChild(pageItem(a, 0), "sky")
        const snowSky = findChild(pageItem(a, 1), "sky")
        verify(lisbonSky.onScreen)
        verify(!snowSky.onScreen)
        const slow = snowSky.slow
        wait(200)
        compare(snowSky.slow, slow)
        h.pager.currentIndex = 1
        tryCompare(h.pager, "moving", false, 3000)
        tryVerify(() => snowSky.onScreen, 3000)
        if (!KitMotion.reduced)
            tryVerify(() => snowSky.slow !== slow, 3000)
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

    // A swipe right after a vertical scroll, while the page still coasts, must page (the page's
    // Flickable used to take that first press for itself).
    function test_swipeWhileThePageStillCoasts() {
        const a = app()
        const h = home(a)
        const scroll = findChild(pageItem(a, 0), "weatherScroll")
        verify(scroll)
        drag(Qt.point(300, 600), Qt.point(300, 200), 4)         // fast upward scroll: it keeps coasting
        verify(scroll.contentY > 0)
        verify(scroll.flicking, "the page is coasting")
        drag(Qt.point(330, 700), Qt.point(60, 700), 12)
        tryCompare(h.pager, "currentIndex", 1, 3000)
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

    // Start-up guard: the tiles below the fold and the neighbouring places are not part of the
    // first frame.
    function test_firstFrameBuildsOnlyWhatIsOnScreen() {
        KitSettings.restartStartup()
        const a = createTemporaryObject(appComp, tc)
        verify(a)
        compare(home(a).pager.cacheBuffer, 0)
        tryVerify(() => pageItem(a, 0) !== null, 3000)
        // (Only while the timers that build the rest have not fired: a loaded machine may be late.)
        const loader = findChild(pageItem(a, 0), "detailTilesLoader")
        verify(loader)
        if (!loader.active)
            compare(findChild(pageItem(a, 0), "detailTiles"), null)
        // (The pager always has the place next to the one on screen; not the ones after it.)
        if (home(a).pager.cacheBuffer === 0)
            compare(pageItem(a, 2), null)
        verify(findChild(pageItem(a, 0), "hourlyCard"))
        tryVerify(() => findChild(pageItem(a, 0), "detailTiles") !== null, 5000)
        tryVerify(() => pageItem(a, 2) !== null, 5000)
    }

    function test_detailTiles() {
        const a = app()
        const lisbon = pageItem(a, 0)
        // Built after the first frame (below the fold).
        tryVerify(() => findChild(lisbon, "tilePressure") !== null, 5000)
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

    // ------------------------------------------------------------------ toolbar, header, cards

    function luminance(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }

    function test_bottomBarTintFollowsTheSky() {
        const a = app()
        const h = home(a)
        const bar = findChild(h, "bottomBar")
        const lisbon = pageItem(a, 0)
        verify(Qt.colorEqual(bar.tint, Sky.colors(lisbon.kind, lisbon.daylight).bottom))
        const sunnyTint = String(bar.tint)
        h.jumpTo(2)
        tryCompare(h.pager, "currentIndex", 2, 3000)
        const storm = pageItem(a, 2)
        compare(storm.kind, "thunder")
        verify(Qt.colorEqual(bar.tint, Sky.colors(storm.kind, storm.daylight).bottom))
        verify(!Qt.colorEqual(bar.tint, Qt.color(sunnyTint)))
        // No dark band: the bar's bottom edge is the sky colour, not a fixed navy.
        compare(bar.height, 50 + KitTheme.safeBottom)
        const img = grabImage(h)
        const px = img.pixel(20, h.height - 4)
        const sky = Qt.color(Sky.colors(storm.kind, storm.daylight).bottom)
        verify(Math.abs(px.r - sky.r) < 0.08 && Math.abs(px.g - sky.g) < 0.08 && Math.abs(px.b - sky.b) < 0.08,
               "bar bottom " + px + " vs sky " + sky)
    }

    function test_pinnedHeaderHasNoFill() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const header = findChild(lisbon, "pinnedHeader")
        lisbon.flickable.contentY = 400
        tryCompare(lisbon, "collapse", 1, 2000)
        compare(header.children[0].opacity, 0)
        for (let i = 0; i < header.children.length; ++i) {
            const c = header.children[i]
            verify(!(c.color !== undefined && c.visible && c.opacity > 0 && c.color.a > 0 && c.width >= header.width), "opaque fill in the header")
        }
        // The sun keeps shining through the header area: its disc is untouched.
        const sun = findChild(lisbon, "sun")
        verify(sun.visible)
        const img = grabImage(lisbon)
        const p = sun.mapToItem(lisbon, 0, 0)
        const c = img.pixel(Math.round(p.x), Math.round(p.y))
        verify(c.r > 0.9 && c.g > 0.8, "sun disc colour at its centre: " + c)
        // Hero typography and the collapsed line.
        compare(findChild(lisbon, "cityName").font.pixelSize, 28)
        compare(findChild(lisbon, "collapsedLine").opacity, 1)
        compare(findChild(lisbon, "collapsedLine").text, "21°  |  Sunny")
        lisbon.flickable.contentY = 0
        tryCompare(lisbon, "collapse", 0, 2000)
        compare(findChild(lisbon, "cityName").font.pixelSize, 34)
        compare(findChild(lisbon, "currentTemp").font.pixelSize, 96)
        compare(findChild(lisbon, "currentTemp").font.weight, Font.ExtraLight)
    }

    function test_cardStacking() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const daily = findChild(lisbon, "dailyCard")
        const scroll = lisbon.flickable
        tryVerify(() => daily.y > 100, 2000)            // laid out below the hourly card
        const top = (daily.mapToItem(scroll, 0, 0).y + scroll.contentY)
        // Not stuck while the card is below the header.
        compare(daily.stuck, false)
        compare(daily.headerY, 0)
        // Card top 40 pt above the header line: the header row sticks there, the body shrinks.
        scroll.contentY = top - lisbon.headerBottom + 40
        wait(50)
        verify(daily.stuck)
        compare(daily.headerY, 40)
        const headerInView = daily.mapToItem(lisbon, 0, daily.headerY).y
        verify(Math.abs(headerInView - lisbon.headerBottom) < 0.5, "sticky header at " + headerInView)
        const body1 = daily.visibleBodyHeight
        scroll.contentY += 100
        wait(50)
        verify(Math.abs(daily.mapToItem(lisbon, 0, daily.headerY).y - lisbon.headerBottom) < 0.5)
        verify(daily.visibleBodyHeight < body1 - 99)
        // Scrolled past: the header is pushed away by the next card and the card disappears.
        scroll.contentY = top + daily.height + 20
        wait(50)
        verify(daily.covered)
        compare(daily.visibleBodyHeight, 0)
        // Tiles of one row stick together.
        const uv = findChild(lisbon, "tileUv"), sun = findChild(lisbon, "tileSun")
        scroll.contentY = (uv.mapToItem(scroll, 0, 0).y + scroll.contentY) - lisbon.headerBottom + 30
        wait(50)
        compare(uv.headerY, 30)
        compare(sun.headerY, 30)
    }

    function test_cardsSubdueParticles() {
        const a = app()
        const h = home(a)
        h.jumpTo(2)
        tryCompare(h.pager, "currentIndex", 2, 3000)
        const storm = pageItem(a, 2)
        // Particles live in the sky, which is under the scrolling content.
        const sky = findChild(storm, "sky"), scroll = storm.flickable
        verify(storm.children.indexOf(sky) < storm.children.indexOf(scroll))
        verify(sky.z <= scroll.z)
        // Inside a card (a text-free band at the top of each ten-day row) the rain and the clouds
        // behind it are reduced to a small luminance range.
        const daily = findChild(storm, "dailyCard")
        scroll.contentY = (daily.mapToItem(scroll, 0, 0).y + scroll.contentY) - 140
        wait(100)
        const img = grabImage(storm)
        let worst = 0
        for (let r = 1; r < 6; ++r) {
            const row = findChild(daily, "dayRow" + r)
            const p = row.mapToItem(storm, 0, 0)
            let lo = 1, hi = 0
            for (let y = p.y + 3; y < p.y + 9; y += 2) {
                for (let x = p.x + 18; x < p.x + row.width - 18; x += 3) {
                    if (x > p.x + 96 && x < p.x + 140)
                        continue                                   // the condition glyph column
                    const l = luminance(img.pixel(Math.round(x), Math.round(y)))
                    lo = Math.min(lo, l)
                    hi = Math.max(hi, l)
                }
            }
            worst = Math.max(worst, hi - lo)
        }
        verify(worst < 0.25, "luminance range inside the card: " + worst)
    }

    function test_hourlyGlyphsStayInsideTheCard() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const card = findChild(lisbon, "hourlyCard")
        card.strip.contentX = 200
        lisbon.flickable.contentY = 260                // stacked: the strip is half clipped as well
        wait(100)
        const img = grabImage(lisbon)
        const skyImg = grabImage(findChild(lisbon, "sky"))
        const top = card.mapToItem(lisbon, 0, 0).y
        let diff = 0
        for (let y = Math.max(0, top); y < top + card.height && y < lisbon.height; y += 2) {
            for (let x = lisbon.width - 8; x < lisbon.width; x += 2) {
                const p = img.pixel(x, y), q = skyImg.pixel(x, y)
                diff = Math.max(diff, Math.abs(p.r - q.r) + Math.abs(p.g - q.g) + Math.abs(p.b - q.b))
            }
        }
        verify(diff < 0.06, "glyphs painted outside the card: " + diff)
    }

    function test_cardGlyphsMeanWhatTheySay() {
        const a = app()
        const lisbon = pageItem(a, 0)
        const want = { hourlyCard: Glyphs.clock, dailyCard: Glyphs.calendar, tileUv: Glyphs.sunRays,
                       tileSun: Glyphs.sunset, tileWind: Glyphs.wind, tilePrecip: Glyphs.droplet,
                       tileFeels: Glyphs.thermometer, tileHumidity: Glyphs.humidity,
                       tileVisibility: Glyphs.eye, tilePressure: Glyphs.gauge }
        for (const n in want)
            compare(findChild(lisbon, n).glyph, want[n], n)
    }

    function test_dotTapSpringsThePager() {
        const a = app()
        const h = home(a)
        const start = h.pager.contentX
        const target = start + 2 * h.pager.width
        // A spring, not a jump: some frame shows the pager between the pages (every frame is
        // watched; one sample after a fixed wait can land before the first on a slow host).
        let between = 0
        const watch = () => {
            if (h.pager.contentX > start + 1 && h.pager.contentX < target - 1)
                between++
        }
        h.pager.contentXChanged.connect(watch)
        mouseClick(findChild(h, "dot2"))
        tryCompare(h.pager, "currentIndex", 2, 3000 * KitSettings.timeoutScale)
        tryVerify(() => Math.abs(h.pager.contentX - target) < 0.5, 3000 * KitSettings.timeoutScale)
        h.pager.contentXChanged.disconnect(watch)
        verify(between > 0, "no intermediate contentX")
    }

    function test_detailSheetFromTheHourlyCard() {
        const a = app()
        const h = home(a)
        const lisbon = pageItem(a, 0)
        const card = findChild(lisbon, "hourlyCard")
        const p = card.mapToItem(tc, 30, 50)             // the summary line, outside the strip
        mouseClick(tc, p.x, p.y)
        const sheet = h.detailSheet
        tryVerify(() => sheet.presented, 2000)
        compare(sheet.metric, "conditions")
        compare(sheet.day, 0)
        compare(findChild(sheet, "detailTitle").text, "Conditions")
        const chart = findChild(sheet, "detailChart")
        compare(chart.hours.length, 24)
        tryVerify(() => Math.abs(sheet.position - sheet.largeY) < 2, 3000)
        // Scrub across the chart: the hour under the finger follows.
        compare(chart.scrubHour, -1)
        const c0 = chart.mapToItem(tc, 20, 120)
        mousePress(tc, c0.x, c0.y)
        mouseMove(tc, c0.x + 60, c0.y, 30)
        const first = chart.scrubHour
        verify(first > 0)
        mouseMove(tc, c0.x + 200, c0.y, 30)
        verify(chart.scrubHour > first)
        mouseRelease(tc, c0.x + 200, c0.y)
        compare(chart.scrubHour, -1)
        // Accessibility: one element per hour.
        let spoken = 0
        for (let i = 0; i < chart.children.length; ++i) {
            const n = chart.children[i].Accessible.name
            if (n.indexOf("degrees") > 0 && n.indexOf(":") === 2)
                ++spoken
        }
        compare(spoken, 24)
        // Another day and another metric.
        mouseClick(findChild(sheet, "dayButton3"))
        compare(sheet.day, 3)
        compare(chart.nowLocal, -1)
        sheet.metric = "precipitation"
        compare(chart.bars, true)
        compare(chart.range.hi, 100)
        sheet.dismiss()
        tryVerify(() => !sheet.presented, 2000)
    }

    function test_dayRowOpensThatDay() {
        const a = app()
        const h = home(a)
        const lisbon = pageItem(a, 0)
        lisbon.flickable.contentY = 200
        wait(50)
        const row = findChild(lisbon, "dayRow2")
        mouseClick(row)
        tryVerify(() => h.detailSheet.presented, 2000)
        compare(h.detailSheet.day, 2)
        tryVerify(() => Math.abs(h.detailSheet.position - h.detailSheet.largeY) < 2, 3000)
        mouseClick(findChild(h.detailSheet, "detailDone"))
        tryVerify(() => !h.detailSheet.presented, 2000)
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

    // Opens the places list's more menu and picks row i.
    function pickMore(page, i) {
        mouseClick(findChild(page, "placesMore"))
        tryCompare(page.moreMenu, "presented", true, 2000)
        wait(400)
        const row = findChild(page.moreMenu, "menuItem" + i)
        verify(row)
        mouseClick(row)
        tryCompare(page.moreMenu, "presented", false, 2000)
    }

    function test_unitsSwitchEverywhere() {
        const a = app()
        const page = openPlaces(a)
        compare(a.store.imperial, false)
        pickMore(page, 2)                                        // Fahrenheit
        compare(a.store.imperial, true)
        compare(findChild(findChild(page, "place0"), "cardTemp").text, "70°")
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
        compare(findChild(pageItem(a, 0), "currentTemp").text, "70°")
        const day = a.store.forecasts[a.store.locations[0].id].daily[0]
        compare(findChild(pageItem(a, 0), "highLow").text, "H:" + Fmt.temp(day.max, true) + "   L:" + Fmt.temp(day.min, true))
        compare(Fmt.temp(day.max, true) !== Fmt.temp(day.max, false), true)
    }

    function typeSearch(page, text) {
        const field = findChild(page, "searchInput")
        mouseClick(findChild(page, "searchField"))
        field.forceActiveFocus()
        for (const ch of text)
            keyClick(ch)
    }

    function test_searchPreviewThenAdd() {
        const a = app()
        const page = openPlaces(a)
        compare(page.title, "Weather")
        verify(!page.searchMode)
        typeSearch(page, "Par")
        compare(page.searchMode, true)
        tryCompare(a.store, "searchQuery", "Par", 2000)
        waitForResult(page, 0)
        compare(findChild(page, "result0").title, "Paris")
        compare(findChild(page, "placesList").visible, false)
        wait(100)
        mouseClick(findChild(page, "result0"))
        // The preview: the full page of Paris in a sheet, nothing saved yet.
        const sheet = page.previewSheet
        tryVerify(() => sheet.presented && sheet.visible, 2000)
        tryVerify(() => Math.abs(sheet.position - sheet.largeY) < 2, 3000)
        compare(a.store.locations.length, 4)
        compare(sheet.place.name, "Paris")
        tryVerify(() => a.store.forecasts[sheet.placeId] !== undefined, 3000)
        compare(findChild(sheet, "cityName").text, "Paris")
        verify(findChild(sheet, "hourlyCard").visible)
        compare(a.nav.depth, 2)
        // Add: appended, sheet and search closed, the new card flashes.
        mouseClick(findChild(sheet, "previewAdd"))
        tryVerify(() => !sheet.presented, 2000)
        compare(a.store.locations.length, 5)
        compare(a.store.locations[4].name, "Paris")
        tryVerify(() => !page.searchMode, 2000)
        compare(page.flashId, a.store.locations[4].id)
        tryVerify(() => findChild(findChild(page, "place4"), "flash").visible, 1000)
        tryCompare(page, "flashId", "", 3000)
        // Its card opens its page.
        mouseClick(findChild(page, "place4"))
        tryCompare(a.nav, "depth", 1, 3000)
        tryCompare(home(a).pager, "currentIndex", 4, 3000)
        compare(findChild(pageItem(a, 4), "cityName").text, "Paris")
    }

    function test_searchPreviewCancelKeepsTheList() {
        const a = app()
        const page = openPlaces(a)
        typeSearch(page, "sy")
        tryCompare(a.store, "searchQuery", "sy", 2000)
        waitForResult(page, 0)
        compare(findChild(page, "result0").title, "Sydney")
        compare(findChild(page, "result0").subtitle, "New South Wales, Australia")
        wait(100)
        mouseClick(findChild(page, "result0"))
        const sheet = page.previewSheet
        tryVerify(() => sheet.presented, 2000)
        tryVerify(() => a.store.forecasts[sheet.placeId] !== undefined, 3000)
        const view = findChild(sheet, "previewView")
        verify(view.daylight < 0.05)                             // 01:00 there: night
        verify(findChild(view, "moon").visible)
        verify(findChild(view, "sun").visible === false)
        const id = sheet.placeId
        tryVerify(() => Math.abs(sheet.position - sheet.largeY) < 2, 3000)
        mouseClick(findChild(sheet, "previewCancel"))
        tryVerify(() => !sheet.presented, 2000)
        compare(a.store.locations.length, 4)
        tryVerify(() => a.store.forecasts[id] === undefined, 2000)   // the preview is forgotten
        compare(page.searchMode, true)                              // still searching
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
        const y = swipe.mapToItem(tc, 0, swipe.height / 2).y
        drag(Qt.point(300, y), Qt.point(240, y), 8)              // a partial drag reveals the action
        tryVerify(() => swipe.revealed > 20, 2000)
        verify(findChild(swipe, "swipeAction_remove"))
        swipe.trigger("remove")
        tryVerify(() => a.store.locations.length === 3, 2000)
        tryVerify(() => findChild(page, "place3") === null, 2000)
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
        tryVerify(() => home(a).ids.length === 3, 2000)
    }

    function test_placeCardsAreAccessibleButtons() {
        const a = app()
        const page = openPlaces(a)
        const card = findChild(findChild(page, "place0"), "locationCard")
        compare(card.Accessible.role, Accessible.Button)
        verify(card.Accessible.name.indexOf("Lisbon") === 0)
        verify(card.Accessible.name.indexOf("21") > 0)
    }

    function test_placeCardsFollowTheSpec() {
        const a = app()
        const page = openPlaces(a)
        const card = findChild(page, "place0")
        compare(card.height, 116)
        compare(findChild(page, "place1").y - card.y, 116 + 10)
        verify(findChild(card, "cardSun").visible)               // Lisbon: clear sky
        verify(findChild(findChild(page, "place3"), "cardCloud").visible)
        compare(findChild(card, "cardName").font.weight, Font.Bold)
    }

    function test_editListReorders() {
        const a = app()
        const page = openPlaces(a)
        pickMore(page, 0)                                        // Edit List
        tryCompare(page, "editing", true)
        tryVerify(() => page.editMix > 0.99, 2000)
        compare(findChild(page, "place0").height, 64)
        verify(findChild(page, "editRemove0").visible)
        verify(!findChild(findChild(page, "place0"), "cardTemp").visible)
        // Drag Oslo (last) by its handle to the top: the others make room, one selection tick per slot.
        KitHaptics.reset()
        const handle = findChild(page, "dragHandle3")
        const p = handle.mapToItem(tc, handle.width / 2, handle.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 12; ++i)
            mouseMove(tc, p.x, p.y - 240 * i / 12, 25)
        tryCompare(page, "dragTo", 0, 1000)
        verify(findChild(page, "place0").shift > 0)              // Lisbon moved down a row
        verify(KitHaptics.eventCount >= 3)
        mouseRelease(tc, p.x, p.y - 240)
        tryCompare(page, "dragFrom", -1, 1000)
        compare(a.store.locations.map(l => l.name).join(","), "Oslo,Lisbon,Reykjavik,Singapore")
        // Remove from the edit list.
        mouseClick(findChild(page, "editRemove3"))
        tryCompare(a.store.locations, "length", 3)
        mouseClick(findChild(page, "placesDone"))
        tryCompare(page, "editing", false)
        tryVerify(() => page.editMix < 0.01, 2000)
        compare(findChild(findChild(page, "place0"), "cardName").text, "Oslo")
        compare(findChild(page, "place0").height, 116)
        a.nav.pop()
        tryCompare(a.nav, "depth", 1, 3000)
        tryVerify(() => home(a).ids[0] === a.store.locations[0].id, 2000)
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
