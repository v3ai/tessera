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
            spy.clear()
            tryVerify(() => library.searchProgress < 0.01 && library.folderProgress < 0.01, 3000)
        }
        function cleanup() { AppWindowModel.closeAll() }

        function cardIds() { return library.cards.map(c => c.id) }
        function waitSettled(prop, v) { tryVerify(() => Math.abs(library[prop] - v) < 0.01, 3000) }

        function test_contract() {
            verify(library.visible)
            verify(spy.valid)
        }

        function test_cardOrderAndCategories() {
            const ids = cardIds()
            compare(ids[0], "suggestions")
            compare(ids[1], "recent")
            // mock apps: every category except "other" is populated
            compare(ids.slice(2), ["social", "productivity", "utilities", "entertainment", "creativity", "information"])
            const social = library.cards.find(c => c.id === "social")
            compare(social.apps.map(a => a.name), ["Messages", "Phone"])
            const util = library.cards.find(c => c.id === "utilities")
            verify(util.apps.length > 4)
            compare(library.cards[0].apps.length, 7)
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
            const card = find(library, "card_suggestions")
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
            waitForRendering(top)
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
            waitForRendering(top)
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
            waitForRendering(top)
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
