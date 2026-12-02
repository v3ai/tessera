import QtQuick
import QtTest
import Tessera.Core
import Tessera.Search

Item {
    id: root
    width: 393
    height: 851

    // Stand-in for the home screen / app below the overlay.
    Item {
        id: below
        anchors.fill: parent
        property int taps: 0
        property int drags: 0
        TapHandler { onTapped: below.taps++ }
        DragHandler { target: null; onActiveChanged: if (active) below.drags++ }
    }

    SearchOverlay { id: search; anchors.fill: parent }

    TestCase {
        name: "Search"
        when: windowShown

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            SearchEngine.resetLaunchCounts()
            search.query = ""
            wait(30)   // let queued settle() calls run
            tryCompare(search, "shown", 0, 3000)
        }
        function cleanup() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }

        function allByName(item, name, out) {
            out = out || []
            if (item.objectName === name)
                out.push(item)
            for (var i = 0; i < item.children.length; ++i)
                allByName(item.children[i], name, out)
            return out
        }
        function rows() { return allByName(search, "resultRow") }
        function rowFor(kind, id) {
            var rs = rows()
            for (var i = 0; i < rs.length; ++i)
                if (rs[i].resultKind === kind && (id === undefined || rs[i].resultId === id))
                    return rs[i]
            return null
        }
        function openSearch() {
            ShellState.searchOpen = true
            tryCompare(search, "shown", 1, 3000)
        }
        function clickCenter(item) {
            wait(600)   // sections spring in/out as the query changes; let them settle
            var p = item.mapToItem(root, item.width / 2, item.height / 2)
            mouseClick(root, p.x, p.y)
        }

        // Performance guard: typing rebinds the pooled result rows instead of destroying
        // and creating them on every keystroke (1.7 -> 0.6 ms per keystroke on the host).
        function test_typingKeepsTheRows() {
            openSearch()
            search.query = "c"
            tryVerify(function () { return rows().length >= 3 }, 3000)
            var before = rows()
            search.query = "ca"
            search.query = "c"
            var after = rows()
            compare(after.length, before.length)
            for (var i = 0; i < after.length; ++i)
                verify(before.indexOf(after[i]) >= 0, "row " + i + " kept")
            // a narrower query hides rows instead of destroying them
            search.query = "calc"
            tryVerify(function () { return rows().length < before.length }, 3000)
            search.query = "c"
            for (i = 0; i < rows().length; ++i)
                verify(before.indexOf(rows()[i]) >= 0, "row " + i + " reused")
        }

        // ---------------------------------------------------------- visibility / follow
        function test_hiddenWhenClosed() {
            verify(!search.visible)
            compare(search.shown, 0)
        }
        function test_pullFollowsProgress1to1() {
            for (var p of [0.1, 0.35, 0.8, 0.5]) {      // also scrubbing back
                ShellState.searchProgress = p
                compare(search.shown, p)
                verify(search.visible)
            }
            var content = allByName(search, "searchHeader")[0].parent
            verify(content.opacity > 0 && content.opacity < 1)
            ShellState.searchProgress = 1
            compare(content.opacity, 1)
        }
        function test_releaseOpensWithSpring() {
            ShellState.searchProgress = 0.4
            compare(search.shown, 0.4)
            // home releases: progress reset, open decided
            ShellState.searchProgress = 0
            ShellState.searchOpen = true
            wait(40)
            var mid = search.shown
            verify(mid >= 0.4 && mid < 1, "mid-flight value " + mid)   // no dip back to 0
            tryCompare(search, "shown", 1, 3000)
        }
        function test_releaseKeepsFingerVelocity() {
            ShellState.searchProgress = 0.05
            for (var p = 0.1; p <= 0.5; p += 0.05) {   // a fast pull: ~0.05 per 8 ms
                wait(8)
                ShellState.searchProgress = p
            }
            var at = search.shown
            ShellState.searchProgress = 0
            ShellState.searchOpen = true
            if (Session.timeoutScale > 1) {
                // Slow runner (aarch64 under emulation): the pull's speed is measured on the
                // wall clock and frames come late, so 24 ms may not render one. Check only
                // that the release carries on forward instead of dipping or stalling.
                tryVerify(function() { return search.shown > at }, 1000 * Session.timeoutScale,
                          "continues forward after release")
            } else {
                wait(24)
                var moved = search.shown - at
                console.log("moved after release", moved)
                verify(moved > 0.15, "continues at finger speed, moved " + moved)
            }
            tryCompare(search, "shown", 1, 3000 * Session.timeoutScale)
        }
        function test_releaseCancelledSpringsClosed() {
            ShellState.searchProgress = 0.3
            ShellState.searchProgress = 0
            tryCompare(search, "shown", 0, 3000)
            verify(!ShellState.searchOpen)
        }
        function test_interruptOpeningWithClose() {
            ShellState.searchProgress = 0.4
            ShellState.searchProgress = 0
            ShellState.searchOpen = true
            wait(60)
            var v = search.shown
            verify(v > 0.4 && v < 1)
            ShellState.searchOpen = false          // retarget mid-flight
            wait(30)
            verify(search.shown < 1)
            tryCompare(search, "shown", 0, 3000)
        }
        function test_opensImmediatelyWhenStateAlreadyOpen() {
            openSearch()
            compare(search.shown, 1)
            verify(search.visible)
        }

        // ---------------------------------------------------------- field + keyboard
        function test_fieldFocusedOnOpen() {
            var input = allByName(search, "searchInput")[0]
            var n = search.focusRequests
            ShellState.searchOpen = true
            // synchronously, within the same frame: the keyboard rises with the field
            verify(input.activeFocus)
            compare(search.focusRequests, n + 1)
            ShellState.searchOpen = false
            verify(!input.activeFocus)
        }
        function test_fieldFocusedAfterPullRelease() {
            var input = allByName(search, "searchInput")[0]
            ShellState.searchProgress = 0.4
            ShellState.searchProgress = 0.7
            ShellState.searchProgress = 0
            ShellState.searchOpen = true
            verify(input.activeFocus)
            tryCompare(search, "shown", 1, 3000)
            verify(input.activeFocus)
        }
        function test_typingFiltersResults() {
            openSearch()
            keyClick("c")
            keyClick("a")
            keyClick("l")
            compare(search.query, "cal")
            verify(rowFor("app", "org.tessera.mock.calendar") || rowFor("app", "org.tessera.mock.calculator"))
            verify(rowFor("web") !== null)
        }
        function test_clearAndCloseResetQuery() {
            openSearch()
            search.query = "phone"
            verify(rows().length > 0)
            ShellState.searchOpen = false
            tryCompare(search, "shown", 0, 3000)
            compare(search.query, "")
        }
        function test_resultsAvoidKeyboard() {
            openSearch()
            var list = allByName(search, "searchResults")[0]
            var full = list.height
            ShellState.keyboardHeight = 300
            ShellState.keyboardVisible = true
            tryVerify(function () { return list.height < full - 250 }, 3000)
            ShellState.keyboardHeight = 0
            ShellState.keyboardVisible = false
            tryVerify(function () { return Math.abs(list.height - full) < 1 }, 3000)
        }

        // ---------------------------------------------------------- results + launch
        function test_topHitOnlyOnce() {
            openSearch()
            search.query = "calen"
            compare(allByName(search, "section_top").length, 1)
            var cal = []
            var rs = rows()
            for (var i = 0; i < rs.length; ++i)
                if (rs[i].resultId === "org.tessera.mock.calendar") cal.push(rs[i])
            compare(cal.length, 1)
            verify(cal[0].big)
        }
        function test_enterLaunchesTopHit() {
            openSearch()
            search.query = "calen"
            keyClick(Qt.Key_Return)
            compare(ShellState.launchingAppId, "org.tessera.mock.calendar")
            compare(SearchEngine.lastAction, "app:org.tessera.mock.calendar")
            compare(AppWindowModel.count, 1)
            verify(!ShellState.searchOpen)
            compare(SearchEngine.launchCount("org.tessera.mock.calendar"), 1)
        }
        function test_tapRowLaunchesAndSetsOrigin() {
            openSearch()
            search.query = "notes"
            var r = rowFor("app", "org.tessera.mock.notes")
            verify(r)
            clickCenter(r)
            compare(ShellState.launchingAppId, "org.tessera.mock.notes")
            verify(ShellState.launchOrigin.width > 0 && ShellState.launchOrigin.height > 0)
            verify(!ShellState.searchOpen)
        }
        function test_settingsAppSuggestionsToggleApplyLive() {
            verify(ExternalSettings.begin())
            openSearch()
            verify(allByName(search, "suggestions")[0].visible)
            ExternalSettings.writeJson("home.suggestions", false)
            tryVerify(function () { return !allByName(search, "suggestions")[0].visible }, 3000 * Session.timeoutScale)
            ExternalSettings.writeJson("home.suggestions", true)
            tryVerify(function () { return allByName(search, "suggestions")[0].visible }, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }
        function test_suggestionsAndTapLaunch() {
            openSearch()
            verify(allByName(search, "suggestions")[0].visible)
            var tile = allByName(search, "suggestion_org.tessera.mock.browser")[0]
            verify(tile)
            var p = tile.mapToItem(root, 32, 28)
            mouseClick(root, p.x, p.y)
            compare(ShellState.launchingAppId, "org.tessera.mock.browser")
            verify(!ShellState.searchOpen)
        }
        function test_calculatorRowAndEnter() {
            openSearch()
            search.query = "2+2*3"
            var r = rowFor("calc")
            verify(r)
            compare(r.result.result, "8")
            keyClick(Qt.Key_Return)
            compare(SearchEngine.lastAction, "calc:8")
        }
        function test_calculatorDoesNotEvaluateScript() {
            openSearch()
            search.query = "Qt.quit()+1"
            verify(rowFor("calc") === null)
            search.query = "1/0"
            verify(rowFor("calc") === null)
        }
        function test_webRowEnterWhenNothingMatches() {
            openSearch()
            search.query = "zzqq unmatched"
            compare(allByName(search, "section_top").length, 0)
            keyClick(Qt.Key_Return)
            verify(SearchEngine.lastAction.indexOf("web:https://") === 0)
        }
        function test_settingsRowDeepLink() {
            openSearch()
            search.query = "bluetooth"
            var r = rowFor("setting")
            verify(r)
            clickCenter(r)
            compare(SearchEngine.lastAction, "setting:tessera-settings:bluetooth")
        }
        function test_tapOnRowActivatesInsteadOfDismissOnly() {
            openSearch()
            search.query = "zzqq"            // only the web row
            clickCenter(rowFor("web"))
            verify(SearchEngine.lastAction.indexOf("web:") === 0)
        }

        // ---------------------------------------------------------- dismiss
        function test_tapOutsideDismisses() {
            openSearch()
            mouseClick(root, 196, 700)
            verify(!ShellState.searchOpen)
            tryCompare(search, "shown", 0, 3000)
        }
        function test_cancelDismisses() {
            openSearch()
            clickCenter(allByName(search, "searchCancel")[0])
            verify(!ShellState.searchOpen)
        }
        function test_escapeDismisses() {
            openSearch()
            keyClick(Qt.Key_Escape)
            verify(!ShellState.searchOpen)
        }
        function test_swipeUpTracksFingerAndDismisses() {
            openSearch()
            var h0 = Haptics.eventCount
            mousePress(root, 196, 600)
            for (var i = 1; i <= 6; ++i) { mouseMove(root, 196, 600 - i * 10); wait(8) }
            verify(search.dragging)
            mouseMove(root, 196, 600 - 130)
            wait(8)
            // 1:1 with the finger (the drag threshold offsets the start by a few points)
            fuzzyCompare(search.shown, 1 - 130 / search.dismissTravel, 0.08)
            fuzzyCompare(ShellState.searchProgress, search.shown, 0.001)
            mouseMove(root, 196, 600 - 190)
            wait(8)
            fuzzyCompare(search.shown, 1 - 190 / search.dismissTravel, 0.08)
            verify(Haptics.eventCount > h0, "detent haptic")
            wait(150)                        // finger rests: velocity decays
            mouseRelease(root, 196, 600 - 190)
            verify(!search.dragging)
            verify(!ShellState.searchOpen)
            compare(ShellState.searchProgress, 0)
            tryCompare(search, "shown", 0, 3000)
        }
        function test_shortSwipeSpringsBack() {
            openSearch()
            mousePress(root, 196, 600)
            for (var i = 1; i <= 8; ++i) { mouseMove(root, 196, 600 - i * 6); wait(8) }
            verify(search.dragging)
            verify(search.shown < 1)
            wait(150)
            mouseRelease(root, 196, 600 - 48)
            verify(ShellState.searchOpen)
            tryCompare(search, "shown", 1, 3000)
        }
        function test_catchClosingOverlayMidFlight() {
            openSearch()
            mousePress(root, 196, 600)
            for (var i = 1; i <= 12; ++i) { mouseMove(root, 196, 600 - i * 17); wait(8) }
            wait(150)
            mouseRelease(root, 196, 400)       // closes: springs toward 0
            verify(!ShellState.searchOpen)
            wait(30)
            var v = search.shown
            verify(v > 0.02 && v < 0.6, "closing in flight: " + v)
            // touch it mid-flight: the spring stops under the finger
            mousePress(root, 196, 500)
            for (var j = 1; j <= 4; ++j) { mouseMove(root, 196, 500 + j * 6); wait(8) }
            verify(search.dragging)
            var held = search.shown
            wait(80)
            compare(search.shown, held)         // no animation fights the finger
            // pull it back down: re-opens
            for (var k = 1; k <= 12; ++k) { mouseMove(root, 196, 524 + k * 25); wait(8) }
            wait(150)
            mouseRelease(root, 196, 824)
            verify(ShellState.searchOpen)
            tryCompare(search, "shown", 1, 3000)
        }
        function test_flingDismissesWithShortDistance() {
            openSearch()
            mousePress(root, 196, 600)
            for (var i = 1; i <= 8; ++i) { mouseMove(root, 196, 600 - i * 12); wait(8) }
            mouseRelease(root, 196, 500)
            verify(!ShellState.searchOpen)
            tryCompare(search, "shown", 0, 3000)
        }
        function test_calcCopiesAndStaysOpenWithFeedback() {
            openSearch()
            search.query = "2+2*3"
            var r = rowFor("calc")
            verify(r)
            clickCenter(r)
            compare(SearchEngine.lastAction, "calc:8")
            verify(ShellState.searchOpen)
            compare(r.copied, true)
            compare(allByName(r, "rowSubtitle")[0].text, "Copied")
            tryCompare(search, "copiedId", "", 3000)
        }
        function test_recentsShownAndTappable() {
            SearchEngine.clearRecents()
            openSearch()
            search.query = "notes"
            clickCenter(rowFor("app", "org.tessera.mock.notes"))
            verify(!ShellState.searchOpen)
            compare(SearchEngine.recents[0], "notes")
            tryCompare(search, "shown", 0, 3000)
            openSearch()
            tryCompare(search, "query", "", 3000)
            var rec = allByName(search, "recentRow")
            compare(rec.length, 1)
            clickCenter(rec[0])
            compare(search.query, "notes")
            SearchEngine.clearRecents()
        }
        function test_idleSectionsFadeBetweenStates() {
            openSearch()
            var idle = allByName(search, "idleState")[0]
            tryCompare(idle, "opacity", 1, 2000)
            search.query = "cal"
            tryCompare(idle, "visible", false, 3000)
            verify(allByName(search, "section_top").length === 1)
            search.query = ""
            tryCompare(idle, "opacity", 1, 3000)
        }
        // ---------------------------------------------------------- SR-2 (spec 9.4 / 9.5)
        function test_zeroQueryHasNoSettingsAndEightSuggestions() {
            openSearch()
            compare(allByName(search, "quickSettings").length, 0)
            var n = 0
            var sug = allByName(search, "suggestions")[0]
            function count(it) {
                if (it.objectName && it.objectName.indexOf("suggestion_") === 0) n++
                for (var k = 0; k < it.children.length; ++k) count(it.children[k])
            }
            count(sug)
            compare(n, 8)
        }
        function test_noResultsShowsWebRow() {
            openSearch()
            search.query = "zzzz"
            var nr = allByName(search, "noResults")[0]
            tryVerify(function () { return nr.visible })
            compare(nr.text, "No Results")
            verify(rowFor("web") !== null)
            search.query = "notes"
            tryVerify(function () { return !nr.visible })
        }
        function test_showMoreAndLess() {
            openSearch()
            search.query = "o"
            tryVerify(function () { return allByName(search, "section_apps").length > 0 })
            var sec = allByName(search, "section_apps")[0]
            tryVerify(function () { return sec.visibleItems.length === 4 })
            verify(sec.shownData.items.length > 4)
            var more = allByName(sec, "showMore_apps")[0]
            tryVerify(function () { return more.visible })
            compare(more.text, "Show More")
            clickCenter(more)
            compare(sec.visibleItems.length, sec.shownData.items.length)
            compare(more.text, "Show Less")
            clickCenter(more)
            compare(sec.visibleItems.length, 4)
        }
        function test_matchEmphasisAndGoKey() {
            openSearch()
            search.query = "not"
            tryVerify(function () { return rowFor("app", "org.tessera.mock.notes") !== null })
            var row = rowFor("app", "org.tessera.mock.notes")
            var title = allByName(row, "rowTitle")[0]
            verify(title.text.indexOf("<font") >= 0, title.text)
            compare(title.plain, "Notes")
            var input = allByName(search, "searchInput")[0]
            compare(input.EnterKey.type, Qt.EnterKeyGo)
        }
        function test_reduceMotionSnaps() {
            ShellState.reduceMotion = true
            ShellState.searchOpen = true
            tryCompare(search, "shown", 1, 500)
            ShellState.searchOpen = false
            tryCompare(search, "shown", 0, 500)
            ShellState.reduceMotion = false
        }
        function test_backdropBlocksInputToLowerLayers() {
            ShellState.searchOpen = true
            tryCompare(search, "shown", 1, 3000)
            below.taps = 0; below.drags = 0
            mouseClick(root, 196, 800)
            tryVerify(function () { return !ShellState.searchOpen })
            compare(below.taps, 0)
            compare(below.drags, 0)
        }
    }
}
