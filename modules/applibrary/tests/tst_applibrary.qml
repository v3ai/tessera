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
    }
}
