import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppLibrary
import "../qml/Library.js" as Lib

Item {
    id: top
    width: 393
    height: 851

    AppLibrary { id: library; anchors.fill: parent }
    SignalSpy { id: spy; target: library; signalName: "launchRequested" }
    // The shell's home gesture sits above everything (z 10, bottom strip, late zone), as in the
    // app switcher module; the library must not take the bottom edge from it.
    EdgeSwipeArea {
        id: homeGesture
        objectName: "testHomeGesture"
        name: "home"
        edge: EdgeSwipeArea.BottomEdge
        lateZone: Theme.edge.lateZone
        z: 10
        travel: Theme.screenHeight * 0.45
        property int startedCount: 0
        property real lastVelocity: 0
        onStarted: startedCount++
        onReleased: (v) => lastVelocity = v
    }
    SignalSpy { id: cardAdded; target: cardRepeater; signalName: "itemAdded" }
    SignalSpy { id: cardRemoved; target: cardRepeater; signalName: "itemRemoved" }
    property Item cardRepeater: null
    Component.onCompleted: cardRepeater = find(library, "cardRepeater")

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
    function centerIn(item) { return item.mapToItem(top, item.width / 2, item.height / 2) }

    TestCase {
        name: "AppLibrary"
        when: windowShown

        function init() {
            ShellState.reset()
            library.endSearch()
            library.closeFolder()
            library.recents = []
            library.clearHistory()
            spy.clear()
            wait(50)                                           // let the card grid place rebuilt delegates
            tryVerify(() => library.searchProgress < 0.01 && library.folderProgress < 0.01, 3000)
        }
        function cleanup() { AppWindowModel.closeAll() }

        function cardIds() { return library.cards.map(c => c.id) }
        // The app switcher's part of a launch: the animation ends and the user is home again.
        function backHome() { AppWindowModel.closeAll(); ShellState.launchingAppId = "" }
        function waitSettled(prop, v) { tryVerify(() => Math.abs(library[prop] - v) < 0.01, 3000) }

        // A launch from the library keeps appLibraryOpen true: nothing rebuilds behind the zoom.
        function test_noRebuildWhileLaunching() {
            ShellState.appLibraryOpen = true
            tryVerify(() => !library._dirty, 2000)
            ShellState.launchingAppId = "org.tessera.mock.notes"
            library._schedule()
            verify(library._dirty)
            wait(700)                                          // > two timer ticks
            verify(library._dirty, "no rebuild during the launch")
            ShellState.launchingAppId = ""
            tryVerify(() => !library._dirty, 2000)             // shown again: applies
        }
        function test_contract() {
            verify(library.visible)
            verify(spy.valid)
        }

        // Performance guard: every glass of the library (cards, search bar, search layer,
        // folder, menu) samples the library's one MaterialBackdrop of the wallpaper instead
        // of capturing and blurring on its own (~6 offscreen passes per card and frame
        // while the grid scrolls or the page slides). The software renderer draws the
        // Material fallback, so the wiring is what is checked; README "Performance".
        function test_glassSharesOneBlur() {
            const shared = library.sharedBackdrop
            verify(shared !== null)
            compare(shared.source, Backdrops.wallpaper)
            let patches = 0
            const loose = []
            function walk(it, inPatch) {
                const isPatch = it.backdrop !== undefined && it.shared !== undefined && it.kind !== undefined
                if (isPatch) {
                    patches++
                    if (it.backdrop !== shared)
                        loose.push("patch " + it.kind)
                    inPatch = true
                }
                if (!inPatch && it._rect !== undefined && it.live !== undefined && it.kind !== undefined)
                    loose.push("material " + it.kind)
                for (let i = 0; i < it.children.length; ++i)
                    walk(it.children[i], inPatch)
            }
            walk(library, false)
            verify(patches >= library.cards.length + 4, "cards, search bar, search layer, folder, menu: " + patches)
            compare(loose, [])
        }

        function test_cardOrderAndCategories() {
            const ids = cardIds()
            compare(ids[0], "suggestions")
            compare(ids[1], "recent")
            // mock apps: every category except "other" is populated; without usage the cards go by name
            compare(ids.slice(2), ["creativity", "entertainment", "information", "productivity", "social", "utilities"])
            const social = library.cards.find(c => c.id === "social")
            compare(social.apps.map(a => a.name), ["Messages", "Phone"])
            const util = library.cards.find(c => c.id === "utilities")
            verify(util.apps.length > 4)
            compare(library.cards[0].apps.length, 4)
            compare(library.cards[1].apps.length, 7)
        }

        function test_cardLayout() {
            const card = find(library, "card_utilities")
            verify(card)
            compare(card.big.length, 3)
            verify(card.rest.length > 0 && card.rest.length <= 4)
            verify(find(card, "bigIcon2"))
            verify(find(card, "miniIcon0"))
            // 3 big icons are bigger than the mini ones
            verify(find(card, "bigIcon0").width > find(card, "miniIcon0").width * 1.8)
        }

        function test_recentlyLaunchedFeedsSuggestions() {
            const id = "org.tessera.mock.weather"
            verify(library.cards[0].apps.map(a => a.appId).indexOf(id) < 0)
            library.launch(id, null)
            backHome()
            tryVerify(() => library.cards[0].apps[0].appId === id)
        }

        function test_tapBigIconLaunchesWithOrigin() {
            const card = find(library, "card_social")
            const icon = find(card, "bigIcon0")
            const c = centerIn(icon)
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0], "org.tessera.mock.messages")
            compare(ShellState.launchingAppId, "org.tessera.mock.messages")
            verify(ShellState.launchOrigin.width > 20)
            verify(Math.abs(ShellState.launchOrigin.x + ShellState.launchOrigin.width / 2 - c.x) < 3)
        }

        function test_miniClusterOpensFolderAndZoom() {
            const card = find(library, "card_utilities")
            const mc = centerIn(card.miniItem)
            mouseClick(top, mc.x, mc.y)
            compare(library.openFolderId, "utilities")
            // zooms in, ends fully open
            tryVerify(() => library.folderProgress > 0.05 && library.folderProgress < 0.99, 1000)
            tryVerify(() => library.folderProgress > 0.99, 3000)
            compare(find(library, "folderTitle").text, "Utilities")
            // launch from inside the folder
            const app = find(library, "folderApp0")
            verify(app)
            const c = centerIn(app)
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0], library.cards.find(x => x.id === "utilities").apps[0].appId)
            // tap on the dim closes
            library.closeFolder()
            tryVerify(() => library.folderProgress < 0.01, 3000)
        }

        function test_folderClosesOnOutsideTap() {
            library.openFolder("utilities", null)
            tryVerify(() => library.folderProgress > 0.99, 3000)
            mouseClick(top, 196, 840)
            compare(library.openFolderId, "")
            tryVerify(() => library.folderProgress < 0.01, 3000)
        }

        function test_folderInterruptible() {
            library.openFolder("utilities", null)
            wait(80)
            const mid = library.folderProgress
            verify(mid > 0 && mid < 1)
            library.closeFolder()
            tryVerify(() => library.folderProgress < 0.01, 3000)
        }

        function test_launchOnlyCardMiniIconsLaunch() {
            const card = find(library, "card_recent")
            const c = centerIn(find(card, "miniIcon0"))
            mouseClick(top, c.x, c.y)
            compare(library.openFolderId, "")
            compare(spy.count, 1)
        }

        function test_tapSearchShowsAlphabeticalList() {
            const field = find(library, "searchField")
            const c = centerIn(field)
            mouseClick(top, c.x, c.y)
            verify(library.searching)
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            verify(list.visible)
            compare(list.count, library.sortedApps.length)
            const names = library.sortedApps.map(a => a.name)
            const sorted = names.slice().sort((a, b) => a.toLowerCase() < b.toLowerCase() ? -1 : 1)
            compare(names, sorted)
            verify(find(library, "sectionHeaderB") || find(library, "sectionHeaderC"))
            library.endSearch()
            waitSettled("searchProgress", 0)
        }

        function test_queryFiltersList() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            keyClick(Qt.Key_C)
            keyClick(Qt.Key_A)
            keyClick(Qt.Key_M)
            compare(library.query, "cam")
            const list = find(library, "alphaList")
            compare(list.count, 1)
            tryVerify(() => list.itemAtIndex(0) !== null && list.itemAtIndex(0).name === "Camera")
            verify(!find(library, "scrubber").visible)
            keyClick(Qt.Key_Z)
            keyClick(Qt.Key_Z)
            compare(list.count, 0)
            verify(find(library, "noResults").visible)
        }

        function test_cancelEndsSearch() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const c = centerIn(find(library, "cancelButton"))
            mouseClick(top, c.x, c.y)
            verify(!library.searching)
            compare(library.query, "")
            waitSettled("searchProgress", 0)
        }

        function test_searchResultLaunches() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            const row = list.itemAtIndex(0)
            const c = centerIn(row)
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0], library.sortedApps[0].appId)
        }

        function test_scrubberJumpsAndHaptics() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const scrub = find(library, "scrubber")
            const list = find(library, "alphaList")
            verify(scrub.visible)
            const before = Haptics.eventCount
            // press at "W" (22nd letter of 27) then drag up to "M"
            const x = scrub.width / 2
            const yFor = l => (scrub.letters.indexOf(l) + 0.5) / scrub.letters.length * scrub.height
            const p = scrub.mapToItem(top, x, yFor("W"))
            mousePress(top, p.x, p.y)
            compare(scrub.current, "W")
            // W rows are last: the list scrolls to its end
            tryVerify(() => list.contentY > 500)
            const q = scrub.mapToItem(top, x, yFor("M"))
            mouseMove(top, (p.x + q.x) / 2, (p.y + q.y) / 2)
            mouseMove(top, q.x, q.y)
            compare(scrub.current, "M")
            tryVerify(() => {
                const i = list.indexAt(10, list.contentY + 40)
                return i >= 0 && library.sortedApps[i].name.charAt(0).toUpperCase() >= "M"
                       && library.sortedApps[i].name.charAt(0).toUpperCase() < "T"
            })
            // letter with no apps resolves to the next one that has some
            const e = scrub.mapToItem(top, x, yFor("A"))
            mouseMove(top, e.x, e.y)
            const firstLetter = library.sortedApps[0].name.charAt(0).toUpperCase()
            compare(scrub.current, scrub.resolve("A"))
            compare(scrub.current, firstLetter)
            tryVerify(() => list.contentY < 5)
            compare(Haptics.lastEvent, "selection")
            mouseRelease(top, e.x, e.y)
            compare(scrub.current, "")
            verify(Haptics.eventCount - before >= 3)
        }

        function test_scrubberResolvesToNextAvailableLetter() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const scrub = find(library, "scrubber")
            const avail = {}
            library.sortedApps.forEach(a => { avail[a.name.charAt(0).toUpperCase()] = true })
            const letters = scrub.letters
            // every letter resolves to itself or the next one with apps
            for (const l of letters) {
                const r = scrub.resolve(l)
                verify(avail[r] === true, l + " -> " + r)
                verify(letters.indexOf(r) >= letters.indexOf(l) || r === letters.filter(x => avail[x]).pop())
                if (avail[l])
                    compare(r, l)
            }
            // a gap letter jumps to the same row as its resolved letter
            const gap = letters.find(l => !avail[l] && l !== "#" && scrub.resolve(l) !== "")
            if (gap) {
                const rows = library.sortedApps
                compare(Lib.rowForLetter(rows, gap), Lib.rowForLetter(rows, scrub.resolve(gap)))
            }
            // tick only when the resolved letter changes
            const x = scrub.width / 2
            const yFor = l => (letters.indexOf(l) + 0.5) / letters.length * scrub.height
            const p = scrub.mapToItem(top, x, yFor("A"))
            mousePress(top, p.x, p.y)
            const n = Haptics.eventCount
            const sameResolved = letters.filter(l => scrub.resolve(l) === scrub.current)
            for (const l of sameResolved) {
                const q = scrub.mapToItem(top, x, yFor(l))
                mouseMove(top, q.x, q.y)
            }
            compare(Haptics.eventCount, n)
            mouseRelease(top, p.x, p.y)
        }

        function test_launchFromFolderResetsBaseState() {
            library.openFolder("utilities", null)
            tryVerify(() => library.folderProgress > 0.99, 3000)
            const c = centerIn(find(library, "folderApp0"))
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            compare(library.openFolderId, "")
            tryVerify(() => library.folderProgress < 0.01, 3000)
        }

        function test_launchFromSearchResetsBaseState() {
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            const c = centerIn(list.itemAtIndex(0))
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            verify(!library.searching)
            compare(library.query, "")
            waitSettled("searchProgress", 0)
        }

        function test_folderPullDownDismisses() {
            library.openFolder("utilities", null)
            tryVerify(() => library.folderProgress > 0.99, 3000)
            const folder = find(library, "categoryFolder")
            const title = centerIn(find(library, "folderTitle"))
            mousePress(top, title.x, title.y)
            mouseMove(top, title.x, title.y + 20)
            mouseMove(top, title.x, title.y + 60)
            mouseMove(top, title.x, title.y + 100)
            // The finger rests before lifting: instant synthetic moves would otherwise read
            // as a fling (velocity comes from the last samples) and dismiss a short drag.
            wait(150)
            // 1:1 tracking while the finger is down
            tryVerify(() => folder.dragOffset > 60)
            verify(folder.dragging)
            mouseRelease(top, title.x, title.y + 100)
            // short drag: springs back, stays open
            tryVerify(() => folder.dragOffset < 1, 3000)
            compare(library.openFolderId, "utilities")
            // long drag dismisses
            mousePress(top, title.x, title.y)
            mouseMove(top, title.x, title.y + 40)
            mouseMove(top, title.x, title.y + 120)
            mouseMove(top, title.x, title.y + 220)
            mouseRelease(top, title.x, title.y + 220)
            compare(library.openFolderId, "")
            tryVerify(() => library.folderProgress < 0.01, 3000)
        }

        function test_closingLibraryResets() {
            library.openFolder("utilities", null)
            library.beginSearch()
            ShellState.appLibraryOpen = true
            ShellState.appLibraryOpen = false
            verify(!library.searching)
            compare(library.openFolderId, "")
        }

        // ------------------------------------------------------------ long-press menu (AL-1)
        function holdOn(item) {
            // a launch in an earlier test rebuilds the cards; let the grid place the new delegates
            wait(50)                                           // let the card grid place rebuilt delegates
            let c = centerIn(item)
            tryVerify(() => { const n = centerIn(item); const same = n.x === c.x && n.y === c.y; c = n; return same }, 2000)
            mousePress(top, c.x, c.y)
            wait(650)
            mouseRelease(top, c.x, c.y)
            return c
        }
        function installFakeHome(onHome) {
            fakeLayout.onHome = onHome
            fakeHome.added = []
            Registry.registerObject("homescreen", fakeHome)
        }
        function removeFakeHome() {
            if (Registry.object("homescreen") === fakeHome) Registry.unregisterObject("homescreen")
        }

        function test_longPressShowsMenu() {
            installFakeHome([])
            const before = Haptics.eventCount
            holdOn(find(find(library, "card_social"), "bigIcon0"))
            const menu = find(library, "libraryMenu")
            verify(menu.open)
            compare(library.menuAppId, "org.tessera.mock.messages")
            verify(Haptics.eventCount > before)
            tryVerify(() => menu.shown > 0.95)
            verify(find(menu, "libraryMenu_open") !== null)
            verify(find(menu, "libraryMenu_addToHome") !== null)
            compare(spy.count, 0)                              // holding does not launch
            // a tap outside closes it, without launching
            mouseClick(top, 200, 820)
            compare(menu.open, false)
            compare(spy.count, 0)
            // list rows (search) and folder icons have the menu too
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            holdOn(list.itemAtIndex(0))
            verify(menu.open)
            compare(library.menuAppId, library.sortedApps[0].appId)
            library.closeMenu()
            library.endSearch()
            removeFakeHome()
        }

        function test_addToHomeScreenUnhidesApp() {
            installFakeHome([])
            holdOn(find(find(library, "card_social"), "bigIcon0"))
            const menu = find(library, "libraryMenu")
            tryVerify(() => menu.shown > 0.95)
            const add = find(menu, "libraryMenu_addToHome")
            const c = centerIn(add)
            mouseClick(top, c.x, c.y)
            compare(menu.open, false)
            compare(fakeHome.added, ["org.tessera.mock.messages@1"])   // the last page of two
            compare(Haptics.lastEvent, "notification-success")
            compare(spy.count, 0)
            removeFakeHome()
        }

        function test_menuHiddenActionWhenAlreadyOnHome() {
            installFakeHome(["org.tessera.mock.messages"])
            holdOn(find(find(library, "card_social"), "bigIcon0"))
            const menu = find(library, "libraryMenu")
            verify(menu.open)
            verify(find(menu, "libraryMenu_open") !== null)
            compare(find(menu, "libraryMenu_addToHome"), null)
            // "Open" launches with the icon as origin
            tryVerify(() => menu.shown > 0.95)
            const c = centerIn(find(menu, "libraryMenu_open"))
            mouseClick(top, c.x, c.y)
            compare(spy.count, 1)
            compare(ShellState.launchingAppId, "org.tessera.mock.messages")
            removeFakeHome()
        }

        // ------------------------------------------------------------ drag out (AL-4)
        function test_dragOutRequestsHomeDrag() {
            installFakeHome([])
            fakeHome.drags = []
            ShellState.appLibraryOpen = true
            const icon = find(find(library, "card_social"), "bigIcon0")
            wait(50)                                           // let the card grid place rebuilt delegates
            const c = centerIn(icon)
            mousePress(top, c.x, c.y)
            wait(650)                                          // hold: the menu opens
            verify(library.menuOpen)
            mouseMove(top, c.x + 4, c.y + 4)                   // below the drag threshold
            compare(fakeHome.drags.length, 0)
            mouseMove(top, c.x + 12, c.y + 14)
            mouseMove(top, c.x + 40, c.y + 60)
            verify(!library.menuOpen)                          // the menu gives way to the drag
            verify(library.draggingOut)
            compare(fakeHome.drags[0], "begin app org.tessera.mock.messages")
            compare(fakeHome.drags[1], "move " + Math.round(c.x + 40) + "," + Math.round(c.y + 60))
            mouseRelease(top, c.x + 40, c.y + 60)
            compare(fakeHome.drags[fakeHome.drags.length - 1], "end")
            verify(!library.draggingOut)
            compare(spy.count, 0)                              // a drag never launches
            removeFakeHome()
        }
        function test_dragOutFromListDefersReset() {
            installFakeHome([])
            fakeHome.drags = []
            ShellState.appLibraryOpen = true
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            wait(50)                                           // let the card grid place rebuilt delegates
            const c = centerIn(list.itemAtIndex(0))
            mousePress(top, c.x, c.y)
            wait(650)
            mouseMove(top, c.x + 20, c.y + 20)
            compare(fakeHome.drags[0], "begin app " + library.sortedApps[0].appId)
            verify(library.searching)                          // the library closed but keeps the finger's row
            mouseMove(top, c.x + 30, c.y + 40)
            mouseRelease(top, c.x + 30, c.y + 40)
            compare(fakeHome.drags[fakeHome.drags.length - 1], "end")
            verify(!library.searching)                         // reset once the drag ended
            removeFakeHome()
        }
        // ------------------------------------------------------------ card rules (AL-2)
        function test_suggestionsShowFourLarge() {
            const card = find(library, "card_suggestions")
            compare(card.apps.length, 4)
            compare(card.big.length, 4)
            compare(card.rest.length, 0)
            compare(find(card, "miniCluster").visible, false)
            const b3 = find(card, "bigIcon3")
            verify(b3 !== null)
            compare(b3.width, find(card, "bigIcon0").width)
        }
        function test_cardMetrics() {
            const card = find(library, "card_creativity")       // third card: left column
            fuzzyCompare(card.width, 158, 0.01)
            fuzzyCompare(card.mapToItem(top, 0, 0).x, 27.5, 0.01)
            fuzzyCompare(find(card, "bigIcon0").width, 60, 0.01)
            const util = find(library, "card_utilities")
            fuzzyCompare(find(util, "miniIcon0").width, 26, 0.01)
            const second = find(library, "card_recent")
            fuzzyCompare(second.mapToItem(top, 0, 0).x, 207.5, 0.01)
            const sugg = find(library, "card_suggestions")
            fuzzyCompare(sugg.mapToItem(top, 0, 0).y, 104, 0.5)
            const field = find(library, "searchBar")
            fuzzyCompare(field.mapToItem(top, 0, 0).y, Theme.safeArea.top + 8, 0.01)
            compare(field.height, 36)
        }
        function test_smallCategoryHasNoCluster() {
            const card = find(library, "card_social")              // Messages, Phone
            compare(card.apps.length, 2)
            compare(card.big.length, 2)
            compare(find(card, "miniCluster").visible, false)
            compare(find(card, "clusterButton").enabled, false)
            // pure rule: four apps fill the four slots, five make a cluster
            const four = Lib.buildCards([{ appId: "a", name: "A", categories: ["Game"] }, { appId: "b", name: "B", categories: ["Game"] },
                                         { appId: "c", name: "C", categories: ["Game"] }, { appId: "d", name: "D", categories: ["Game"] }], [], {}, 0)
            compare(four.find(c => c.id === "entertainment").apps.length, 4)
        }
        function test_categoriesOrderedByUsage() {
            const now = Clock.now.getTime()
            // pure: launches order the cards and the apps inside; old launches do not count
            const apps = [{ appId: "a", name: "Alpha", categories: ["Game"] }, { appId: "b", name: "Beta", categories: ["Game"] },
                          { appId: "c", name: "Calc", categories: ["Calculator"] }]
            let h = {}
            h = Lib.recordLaunch(h, "b", now - 3600000)
            h = Lib.recordLaunch(h, "c", now - 1800000)
            h = Lib.recordLaunch(h, "c", now)
            h.a = [now - 20 * 86400000]                           // 20 days ago: outside the window
            const cards = Lib.buildCards(apps, [], h, now)
            compare(cards.slice(1).filter(c => c.id !== "recent").map(c => c.id), ["utilities", "entertainment"])
            compare(cards.find(c => c.id === "entertainment").apps.map(a => a.appId), ["b", "a"])
            compare(cards[0].apps.map(a => a.appId).slice(0, 2), ["c", "b"])   // suggestions by score
            compare(Lib.recordLaunch(h, "b", now).a, undefined)    // pruned
            // live: launches through AppModel reorder the library (the last category by name moves up)
            const id = "org.tessera.mock.music"
            const cat = library.cards.slice(2).find(c => c.apps.some(a => a.appId === id))
            verify(cat.apps[0].appId !== id)
            verify(cardIds()[2] !== cat.id)
            AppModel.launch(id)
            AppModel.launch(id)
            backHome()
            tryVerify(() => cardIds()[2] === cat.id)
            compare(library.cards[0].apps[0].appId, id)
            compare(library.cards.find(c => c.id === cat.id).apps[0].appId, id)
            library.flushHistory()
            compare(JSON.parse(SettingsStore.value("applibrary.launches"))[id].length, 2)
            AppWindowModel.closeAll()
        }
        // ------------------------------------------------------------ launches do not rebuild (#16)
        function cardObjects() {
            const grid = find(library, "cardGrid")
            return grid.children.filter(c => c.objectName.indexOf("card_") === 0)
        }
        function tileObjects() {
            const all = []
            cardObjects().forEach(c => {
                all.push(c)
                ;["bigIcon0", "bigIcon1", "bigIcon2", "miniIcon0", "miniIcon1"].forEach(n => { const t = find(c, n); if (t) all.push(t) })
            })
            return all
        }
        function countItems(item) {
            let n = 1
            for (let i = 0; i < item.children.length; ++i) n += countItems(item.children[i])
            return n
        }
        function test_launchKeepsDelegates() {
            const before = tileObjects()
            verify(before.length > 8)
            const itemsBefore = countItems(library)
            const suggBefore = library.cards[0].apps.map(a => a.appId)
            cardAdded.clear(); cardRemoved.clear()
            const id = "org.tessera.mock.weather"
            verify(suggBefore.indexOf(id) < 0)
            library.launch(id, null)
            AppModel.launch("org.tessera.mock.music")
            wait(600)
            compare(library.cards[0].apps.map(a => a.appId).join(), suggBefore.join())   // not during the launch
            backHome()
            tryVerify(() => library.cards[0].apps[0].appId !== suggBefore[0], 3000)
            const after = tileObjects()
            compare(after.length, before.length)
            for (let i = 0; i < before.length; ++i)
                verify(after.indexOf(before[i]) >= 0, "delegate " + before[i] + " kept its identity")
            compare(cardAdded.count, 0)
            compare(cardRemoved.count, 0)
            compare(countItems(library), itemsBefore)
            // only the order of Suggestions changed: the tiles show the new apps in place
            const sugg = find(library, "card_suggestions")
            compare(find(sugg, "bigIcon0").appId, library.cards[0].apps[0].appId)
            verify(library.cards[0].apps.map(a => a.appId).join() !== suggBefore.join())
        }
        function test_launchDoesNotSignalChangedCardSet() {
            let sets = 0
            const f = () => sets++
            library.cardSetChanged.connect(f)
            library.launch("org.tessera.mock.weather", null)
            backHome()
            tryVerify(() => library.cards[0].apps[0].appId === "org.tessera.mock.weather", 3000)
            compare(sets, 0)                  // the home screen need not draw the library again
            library.cardSetChanged.disconnect(f)
        }
        function test_updateWaitsForIdle() {
            ShellState.launchingAppId = "org.tessera.mock.notes"       // a launch animation is running
            const first = library.cards[0].apps[0].appId
            library.recordLaunch("org.tessera.mock.weather")
            library.recordLaunch("org.tessera.mock.weather")
            wait(700)
            compare(library.cards[0].apps[0].appId, first)             // nothing is touched meanwhile
            ShellState.launchingAppId = ""
            tryVerify(() => library.cards[0].apps[0].appId === "org.tessera.mock.weather", 3000)
        }
        function test_updateWhenLibraryOpens() {
            ShellState.launchingAppId = "org.tessera.mock.notes"
            library.recordLaunch("org.tessera.mock.weather")
            wait(300)
            verify(library.cards[0].apps[0].appId !== "org.tessera.mock.weather")
            ShellState.appLibraryOpen = true                            // about to be shown: apply now
            compare(library.cards[0].apps[0].appId, "org.tessera.mock.weather")
        }
        function test_historyWriteIsDebounced() {
            library.historyWriteDelay = 400
            SettingsStore.remove("applibrary.launches")
            library.recordLaunch("org.tessera.mock.weather")
            library.recordLaunch("org.tessera.mock.music")
            wait(100)
            compare(SettingsStore.value("applibrary.launches", ""), "", "not written during the launch")
            tryVerify(() => SettingsStore.value("applibrary.launches", "") !== "", 3000)
            const h = JSON.parse(SettingsStore.value("applibrary.launches"))
            compare(h["org.tessera.mock.weather"].length, 1)
            compare(h["org.tessera.mock.music"].length, 1)
            // screen off writes right away
            library.recordLaunch("org.tessera.mock.weather")
            ShellState.screenOn = false
            compare(JSON.parse(SettingsStore.value("applibrary.launches"))["org.tessera.mock.weather"].length, 2)
            ShellState.screenOn = true
            library.historyWriteDelay = 5000
        }

        // ------------------------------------------------------------ bottom swipe goes home (#15 item 4)
        function bottomSwipe(x, y0, y1, ms) {
            const steps = 6
            touchEvent(top).press(0, top, x, y0).commit()
            for (let i = 1; i <= steps; ++i) {
                wait(ms / steps)
                touchEvent(top).move(0, top, x, y0 + (y1 - y0) * i / steps).commit()
            }
            touchEvent(top).release(0, top, x, y1).commit()
        }
        function test_bottomSwipeGoesHome() {
            const flick = find(library, "cardsFlick")
            compare(flick.contentY, 0)
            homeGesture.startedCount = 0
            // 1 px above the bottom edge, 150 ms, in the library's card grid
            bottomSwipe(120, top.height - 1, top.height - 260, 150)
            wait(50)
            compare(homeGesture.startedCount, 1, "the home gesture took the stroke")
            verify(homeGesture.lastVelocity > 0)
            verify(Math.abs(flick.contentY) < 1, "the card list did not scroll: " + flick.contentY)
            // also a short, quick one starting just above the strip
            homeGesture.startedCount = 0
            bottomSwipe(200, top.height - 20, top.height - 120, 100)
            wait(50)
            compare(homeGesture.startedCount, 1)
            verify(Math.abs(flick.contentY) < 1, "the card list did not scroll: " + flick.contentY)
        }
        function test_scrollAboveBottomEdgeStillScrolls() {
            const flick = find(library, "cardsFlick")
            homeGesture.startedCount = 0
            bottomSwipe(120, top.height - 120, top.height - 400, 400)
            wait(50)
            compare(homeGesture.startedCount, 0)
            verify(flick.contentY > 20, "scrolled: " + flick.contentY)
            flick.contentY = 0
        }

        function test_pullDownEntersListMode() {
            const flick = find(library, "cardsFlick")
            // a short pull springs back
            mousePress(top, 200, 300)
            for (let i = 1; i <= 6; ++i) mouseMove(top, 200, 300 + i * 6)
            mouseRelease(top, 200, 336)
            tryVerify(() => Math.abs(flick.contentY) < 0.5, 3000)
            verify(!library.searching)
            // past 60 pt: list mode
            mousePress(top, 200, 300)
            for (let i = 1; i <= 12; ++i) mouseMove(top, 200, 300 + i * 20)
            verify(flick.contentY <= -60, "pulled: " + flick.contentY)
            mouseRelease(top, 200, 540)
            verify(library.searching)
            waitSettled("searchProgress", 1)
            library.endSearch()
        }

        // ------------------------------------------------------------ accessibility (AL-3)
        function test_libraryAccessibleNames() {
            const card = find(library, "card_utilities")
            compare(card.Accessible.role, Accessible.Grouping)
            compare(card.Accessible.name, "Utilities")
            const big = find(card, "bigIcon0")
            compare(big.Accessible.role, Accessible.Button)
            compare(big.Accessible.name, AppModel.app(big.appId).name)
            compare(big.Accessible.description, "")
            Badges.set(big.appId, 2)
            compare(big.Accessible.description, "2 notifications")
            Badges.clear()
            const cluster = find(card, "clusterButton")
            compare(cluster.Accessible.role, Accessible.Button)
            compare(cluster.Accessible.name, "More Utilities apps")
            compare(find(library, "searchField").Accessible.name, "Search apps")
            compare(find(library, "scrubber").Accessible.role, Accessible.Slider)
            library.beginSearch()
            waitSettled("searchProgress", 1)
            const list = find(library, "alphaList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            const row = list.itemAtIndex(0)
            compare(row.Accessible.role, Accessible.Button)
            compare(row.Accessible.name, library.sortedApps[0].name)
            library.endSearch()
        }

        function test_holdWithoutMoveDoesNotLaunch() {
            const c = centerIn(find(find(library, "card_social"), "bigIcon0"))
            mousePress(top, c.x, c.y)
            wait(650)
            mouseRelease(top, c.x, c.y)
            compare(spy.count, 0)
            verify(library.menuOpen)
            library.closeMenu()
        }
    }

    // A stand-in for the home screen: layoutModel.find() and addApp() are what the library uses.
    QtObject {
        id: fakeLayout
        property var onHome: []
        readonly property int pageCount: 2
        function find(key) { return onHome.indexOf(key.substring(4)) >= 0 ? ({ where: "page" }) : null }
    }
    QtObject {
        id: fakeHome
        property var added: []
        readonly property var layoutModel: fakeLayout
        function addApp(appId, page) { added = added.concat([appId + "@" + page]); return true }
        property var drags: []
        function beginExternalDrag(kind, payload, p) { drags = drags.concat(["begin " + kind + " " + payload]); ShellState.appLibraryOpen = false; return true }
        function moveExternalDrag(p) { drags = drags.concat(["move " + Math.round(p.x) + "," + Math.round(p.y)]) }
        function endExternalDrag() { drags = drags.concat(["end"]) }
    }
}
