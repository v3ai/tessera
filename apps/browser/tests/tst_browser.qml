import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Browser

// Behaviour of the whole browser UI in mock mode (local fake web, no network).
TestCase {
    id: tc
    name: "Browser"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: rootComp
        BrowserRoot {
            width: 393
            height: 807
            initialTabs: ["https://orchard.example/pruning-in-march", ""]
            barLayout: "bottom"                  // most cases drive the toolbar; compact has its own
        }
    }
    Component {
        id: compactComp
        BrowserRoot {
            width: 393
            height: 807
            initialTabs: ["https://orchard.example/pruning-in-march", ""]
        }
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
    function drag(item, x0, y0, x1, y1, steps) {
        const n = steps || 12
        mousePress(item, x0, y0)
        for (let i = 1; i <= n; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 20)
        mouseRelease(item, x1, y1)
    }
    // The title of a Kit menu row (MenuPanel rows name themselves for accessibility).
    function rowText(row) { return row.Accessible.name }
    function make() {
        const r = createTemporaryObject(rootComp, tc)
        verify(r)
        wait(250)                                   // first polish pass
        tryVerify(() => !r.currentTab.loading, 4000)
        return r
    }
    function typeText(t) {
        for (const ch of t)
            keyClick(ch)
    }
    function settledEdit(r) { tryVerify(() => find(r, "addressBar").editMix > 0.99, 2000) }
    function sheetUp(sheet) { tryVerify(() => sheet.presented && Math.abs(sheet.position - (sheet.detent === "large" ? sheet.largeY : sheet.mediumY)) < 2, 3000) }
    function loaded(r) { tryVerify(() => r.currentTab && !r.currentTab.loading, 4000) }

    function init() { KitHaptics.reset() }
    // Let running springs and loads finish before the root is destroyed (avoids Qt animation-driver races under load).
    function cleanup() { wait(40) }

    // ---------------------------------------------------------------- basics
    function test_opensTabsAndShowsTheDomain() {
        const r = make()
        compare(r.tabCount, 2)
        compare(r.currentIndex, 0)
        compare(r.currentTab.host, "orchard.example")
        compare(r.currentTab.displayTitle, "Pruning In March")
        verify(!r.currentTab.showsStart)
        verify(r.tabItems[1].showsStart)
        compare(find(r, "pillCurrent").host, "orchard.example")
        compare(find(r, "tabCount").text, "2")
    }

    // The status bar belongs to the shell (its touches pull down Notification / Control Center):
    // a page's own top bar, e.g. a site's search field, must start below it.
    function test_pageStartsBelowTheStatusBar() {
        KitSettings.setOverride("safeArea", "44,0,34,0")
        const r = make()
        compare(KitTheme.safeTop, 44)
        const page = r.currentTab.engine
        compare(page.topInset, KitTheme.safeTop)
        const flick = find(page, "pageFlick")
        compare(flick.mapToItem(r, 0, 0).y, KitTheme.safeTop)
        KitSettings.setOverride("safeArea", null)
    }

    function test_typingAnAddressLoadsItAndRecordsHistory() {
        const r = make()
        const before = r.store.historyCount
        mouseClick(find(r, "addressPill"))
        tryCompare(r, "editing", true)
        settledEdit(r)
        tryVerify(() => find(r, "addressField").activeFocus, 2000)
        compare(find(r, "addressField").text, "https://orchard.example/pruning-in-march")
        keyClick(Qt.Key_A, Qt.ControlModifier)
        typeText("kiln.example/essays/brand-new")
        keyClick(Qt.Key_Return)
        tryCompare(r, "editing", false)
        loaded(r)
        compare(r.currentTab.url, "https://kiln.example/essays/brand-new")
        compare(r.currentTab.host, "kiln.example")
        compare(r.store.historyCount, before + 1)
        compare(r.store.historyEntries()[0].url, "https://kiln.example/essays/brand-new")
    }

    function test_searchTextBecomesASearch() {
        const r = make()
        r.openUrl("tide tables")
        loaded(r)
        compare(r.currentTab.host, "duckduckgo.com")
        compare(r.currentTab.displayTitle, "tide tables - Search")
    }

    function test_cancelLeavesEditing() {
        const r = make()
        mouseClick(find(r, "addressPill"))
        tryCompare(r, "editing", true)
        settledEdit(r)
        mouseClick(find(r, "addressCancel"))
        tryCompare(r, "editing", false)
        compare(r.currentTab.host, "orchard.example")
    }

    function test_suggestionsComeFromBookmarksAndHistory() {
        const r = make()
        mouseClick(find(r, "addressPill"))
        tryCompare(r, "editing", true)
        settledEdit(r)
        // nothing typed: favorites + recent
        tryVerify(() => find(r, "suggestion0") !== null, 2000)
        keyClick(Qt.Key_A, Qt.ControlModifier)
        typeText("harb")
        tryVerify(() => find(r, "suggestion2") !== null, 2000)
        const list = find(r, "suggestionList")
        // Nearest the field first: the typed text, the best match, then the section header above.
        compare(list.model[0].kind, "search")
        compare(list.model[1].kind, "bookmark")
        compare(list.model[1].url, "https://harbor.example/tides")
        compare(list.model[2].kind, "header")
        verify(find(r, "suggestion1").mapToItem(r, 0, 0).y < find(r, "suggestion0").mapToItem(r, 0, 0).y)
        mouseClick(find(r, "suggestion1"))
        tryCompare(r, "editing", false)
        loaded(r)
        compare(r.currentTab.url, "https://harbor.example/tides")
    }

    // ---------------------------------------------------------------- navigation
    function test_backAndForward() {
        const r = make()
        r.openUrl("https://kiln.example/slow-software")
        loaded(r)
        const back = find(r, "backButton")
        const fwd = find(r, "forwardButton")
        verify(back.enabled)
        verify(!fwd.enabled)
        mouseClick(back)
        loaded(r)
        compare(r.currentTab.url, "https://orchard.example/pruning-in-march")
        verify(fwd.enabled)
        mouseClick(fwd)
        loaded(r)
        compare(r.currentTab.url, "https://kiln.example/slow-software")
    }

    function test_progressBarShowsWhileLoading() {
        const r = make()
        r.openUrl("https://kiln.example/tidal-notes")
        const bar = find(r, "progressBar")
        tryVerify(() => bar.opacity > 0.5 && bar.width > 0, 1000)
        loaded(r)
        tryVerify(() => bar.opacity < 0.05, 2000)
    }

    function test_linkInThePageNavigates() {
        const r = make()
        const link = find(r.currentTab, "mockLink0")
        verify(link)
        r.currentTab.engine.flickable.contentY = link.mapToItem(r.currentTab.engine.flickable.contentItem, 0, 0).y - 100
        wait(50)
        mouseClick(link)
        loaded(r)
        compare(r.currentTab.host, "orchard.example")
        verify(r.currentTab.url !== "https://orchard.example/pruning-in-march")
    }

    function test_pullToRefreshReloads() {
        const r = make()
        const page = r.currentTab.engine
        compare(page.scrollY, 0)
        drag(page, 196, 150, 196, 420, 20)
        tryVerify(() => r.currentTab.loading, 1500)
        loaded(r)
    }

    // ---------------------------------------------------------------- bar collapse
    function test_barCollapsesOnScrollDownAndReturnsOnScrollUp() {
        const r = make()
        compare(r.barCollapse, 0)
        const full = r.barHeight
        drag(r.currentTab.engine, 196, 600, 196, 150, 15)
        tryVerify(() => r.currentTab.scrollY > 100, 2000)
        tryVerify(() => r.barCollapse > 0.9, 2000)
        verify(r.barHeight < full - 40)
        // tapping the slim bar brings it back (minimised again away from the page end, where the
        // fling may have brought it back already)
        tryVerify(() => !r.currentTab.engine.flickable.moving, 3000)
        r.currentTab.engine.flickable.contentY = 200
        r.currentTab.engine.flickable.contentY = 400
        tryVerify(() => r.barCollapse > 0.9, 2000)
        mouseClick(find(r, "addressPill"))
        tryVerify(() => r.barCollapse < 0.05, 2000)
        // scroll down again (not to the end, where it would come back), then up: it comes back by itself
        r.currentTab.engine.flickable.contentY = 100
        wait(500)                                  // not a double click with the tap above
        drag(r.currentTab.engine, 196, 600, 196, 400, 15)
        tryVerify(() => r.barCollapse > 0.9, 2000)
        drag(r.currentTab.engine, 196, 200, 196, 520, 15)
        tryVerify(() => r.barCollapse < 0.1, 2000)
        tryVerify(() => Math.abs(r.barHeight - full) < 1, 2000)
    }

    function test_minimiseRules() {
        const r = make()
        const f = r.currentTab.engine.flickable
        verify(f.contentHeight - f.height > 600)
        f.contentY = 200                                   // down 200: minimised
        tryCompare(r, "collapseRaw", 1)
        f.contentY = 190                                   // up 10: stays
        wait(50)
        compare(r.collapseRaw, 1)
        f.contentY = 160                                   // up 30 more (40 > 24): back
        compare(r.collapseRaw, 0)
        tryVerify(() => r.barCollapse < 0.01, 2000)
        f.contentY = 400
        compare(r.collapseRaw, 1)
        f.contentY = f.contentHeight - f.height            // the end of the page: back
        compare(r.collapseRaw, 0)
        f.contentY = 300
        f.contentY = 0                                     // the top
        compare(r.collapseRaw, 0)
    }

    function test_releaseSettlesTheBar() {
        const r = make()
        const e = r.currentTab.engine
        const f = e.flickable
        // Slow drag to c < 0.5, rest, lift: back to the full bar.
        f.contentY = 300
        r.collapseRaw = 0
        mousePress(e, 196, 500)
        for (let i = 1; i <= 9; ++i)
            mouseMove(e, 196, 500 - i * 4, 30)
        verify(r.collapseRaw > 0 && r.collapseRaw < 0.5, "partly collapsed: " + r.collapseRaw)
        wait(250)
        mouseRelease(e, 196, 464)
        tryCompare(r, "collapseRaw", 0)
        // Fast flick that ends at c < 0.5: minimised.
        tryVerify(() => !f.moving, 3000)
        f.contentY = 300
        r.collapseRaw = 0
        mousePress(e, 196, 500)
        for (let j = 1; j <= 8; ++j)
            mouseMove(e, 196, 500 - j * 5, 4)
        verify(r.collapseRaw < 0.5, "partly collapsed: " + r.collapseRaw)
        mouseRelease(e, 196, 460, Qt.LeftButton, Qt.NoModifier, 4)
        tryVerify(() => r.barCollapse > 0.99, 2000)
    }

    function test_barStaysFullAtTheTop() {
        const r = make()
        drag(r.currentTab.engine, 196, 300, 196, 360, 6)    // pull down at the top
        wait(300)
        compare(r.barCollapse, 0)
    }

    // ---------------------------------------------------------------- tabs
    function test_swipingTheAddressBarSwitchesTabs() {
        const r = make()
        const pill = find(r, "addressPill")
        drag(pill, 330, 22, 50, 22, 14)                     // swipe left: next tab
        tryCompare(r, "currentIndex", 1)
        verify(r.currentTab.showsStart)
        drag(pill, 60, 22, 340, 22, 14)                     // swipe right: previous tab
        tryCompare(r, "currentIndex", 0)
        // swiping right on the first tab goes nowhere
        drag(pill, 60, 22, 340, 22, 14)
        wait(300)
        compare(r.currentIndex, 0)
    }

    function test_swipingPastTheLastTabOpensANewOne() {
        const r = make()
        r.selectTab(1)
        const pill = find(r, "addressPill")
        compare(r.tabCount, 2)
        drag(pill, 330, 22, 50, 22, 14)
        tryCompare(r, "tabCount", 3)
        compare(r.currentIndex, 2)
        verify(r.currentTab.showsStart)
    }

    function test_tabOverviewSelectAndClose() {
        const r = make()
        mouseClick(find(r, "tabsButton"))
        tryCompare(r, "overviewOpen", true)
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        verify(find(r, "tabCard0").visible)
        verify(find(r, "tabCard1").visible)
        // select the second tab
        mouseClick(find(r, "tabCard1"), 80, 120)
        tryCompare(r, "overviewOpen", false)
        compare(r.currentIndex, 1)
        // close it from the overview with its x button
        mouseClick(find(r, "tabsButton"))
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        mouseClick(find(find(r, "tabCard1"), "tabCardClose"))
        tryCompare(r, "tabCount", 1, 3000)
        compare(r.currentIndex, 0)
        compare(r.currentTab.host, "orchard.example")
    }

    function test_tabOverviewKeepsCardsBelowTheStatusBarAndLabelsClose() {
        const r = make()
        mouseClick(find(r, "tabsButton"))
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        verify(find(r, "tabGrid").topMargin >= KitTheme.safeTop + 16)
        compare(find(find(r, "tabCard0"), "tabCardClose").Accessible.role, Accessible.Button)
        compare(find(find(r, "tabCard0"), "tabCardClose").Accessible.name, "Close tab")
        compare(find(r, "tabsButton").Accessible.role, Accessible.Button)
    }

    function test_addressFieldIsFocusedImmediatelyWhenEditingBegins() {
        const r = make()
        const bar = find(r, "addressBar")
        r.beginEditing()
        const field = find(bar, "addressField")
        verify(field, "address field")
        verify(field.activeFocus, "focused right away")
        settledEdit(r)
        verify(field.activeFocus, "still focused after the spring")
        typeText("abc")
        compare(bar.text.endsWith("abc"), true)
    }

    function test_privateSuggestionsShowNoHistoryOrBookmarks() {
        const r = make()
        r.newTab("", true, true)
        r.beginEditing()
        settledEdit(r)
        typeText("a")
        const sug = find(r, "suggestions")
        compare(sug.isPrivate, true)
        for (const row of sug.rows)
            verify(row.kind === "go" || row.kind === "search", row.kind)
    }

    function test_swipingACardClosesTheTab() {
        const r = make()
        mouseClick(find(r, "tabsButton"))
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        const card = find(r, "tabCard0")
        drag(card, 120, 120, 330, 125, 12)
        tryCompare(r, "tabCount", 1, 3000)
        compare(r.currentTab.showsStart, true)
        // a swipe that stops short springs back
        mouseClick(find(r, "tabsButton"))
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        r.newTab("", false, false)
        compare(r.tabCount, 2)
        drag(find(r, "tabCard0"), 120, 120, 160, 120, 8)
        wait(500)
        compare(r.tabCount, 2)
    }

    function test_closingTheLastTabLeavesAFreshOne() {
        const r = make()
        r.closeTab(1)
        r.closeTab(0)
        compare(r.tabCount, 1)
        verify(r.currentTab.showsStart)
    }

    // Opens a ContextMenu by tapping (or long pressing) `item` and picks row i.
    function pickMenu(r, item, menuName, i, hold) {
        if (hold) {
            mousePress(item)
            wait(1000)
            mouseRelease(item)
        } else {
            mouseClick(item)
        }
        const menu = find(r, menuName)
        tryVerify(() => menu.presented, 2000)
        wait(400)
        const row = find(menu, "menuItem" + i)
        verify(row)
        mouseClick(row)
        tryVerify(() => !menu.presented, 2000)
        return row
    }

    function test_swipeUpOnTheBarOpensTheOverview() {
        const r = make()
        const pill = find(r, "addressPill")
        drag(pill, pill.width / 2, pill.height / 2, pill.width / 2, pill.height / 2 - 120, 10)
        tryCompare(r, "overviewOpen", true)
        verify(!r.editing)
        const ov = find(r, "tabOverview")
        tryVerify(() => ov.progress > 0.99, 3000)
        // The page zoomed into the current card's frame and the card took over.
        const card = find(r, "tabCard0")
        const thumb = find(card, "tabCardThumb")
        const p = thumb.mapToItem(r, 0, 0)
        compare(Math.round(r._zoomRect.x), Math.round(p.x))
        compare(Math.round(r._zoomRect.y), Math.round(p.y))
        compare(Math.round(r._zoomRect.width), Math.round(thumb.width))
        // Window aspect ratio, title under the thumbnail.
        verify(Math.abs(thumb.height / thumb.width - r.height / r.width) < 0.02)
        verify(find(card, "tabCardTitle").mapToItem(card, 0, 0).y > thumb.height)
        tryVerify(() => card.opacity > 0.99, 2000)
        compare(find(r, "overviewGroupLabel").text, "2 Tabs")
        // a short drag does nothing
        mouseClick(find(r, "overviewDone"))
        tryVerify(() => ov.progress < 0.01, 3000)
        drag(pill, pill.width / 2, pill.height / 2, pill.width / 2, pill.height / 2 - 20, 10)
        wait(300)
        verify(!r.overviewOpen)
    }

    function test_cardMenuClosesOtherTabsAndArranges() {
        const r = make()
        r.newTab("https://atlas.example/", false, false)
        r.newTab("https://kiln.example/", false, false)
        compare(r.tabCount, 4)
        r.showOverview()
        tryVerify(() => find(r, "tabOverview").progress > 0.99, 3000)
        // Arrange by website: atlas, kiln, orchard, then the start page (no host) first.
        const card = find(r, "tabCard0")
        mousePress(card, 60, 100)
        wait(1000)
        mouseRelease(card, 60, 100)
        const menu = find(r, "cardMenu")
        tryVerify(() => menu.presented, 2000)
        compare(rowText(find(menu, "menuItem1")), "Close Other Tabs")
        wait(400)
        mouseClick(find(menu, "menuItem3"))
        tryVerify(() => !menu.presented, 2000)
        const hosts = r.tabItems.map((t) => t.host)
        compare(hosts, ["", "atlas.example", "kiln.example", "orchard.example"])
        compare(r.currentTab.host, "orchard.example")       // the current tab stays current
        // Close Other Tabs on the kiln card.
        const kiln = find(r, "tabCard2")
        mousePress(kiln, 60, 100)
        wait(1000)
        mouseRelease(kiln, 60, 100)
        tryVerify(() => menu.presented, 2000)
        wait(400)
        mouseClick(find(menu, "menuItem1"))
        tryCompare(r, "tabCount", 1)
        compare(r.currentTab.host, "kiln.example")
    }

    function test_doneLongPressClosesAllTabs() {
        const r = make()
        r.showOverview()
        tryVerify(() => find(r, "tabOverview").progress > 0.99, 3000)
        pickMenu(r, find(r, "overviewDone"), "tabsMenu", 0, true)
        const alert = find(r, "closeAllAlert")
        tryVerify(() => alert.presented, 2000)
        compare(alert.title, "Close All 2 Tabs?")
        wait(400)
        mouseClick(find(alert, "alertAction1"))
        tryCompare(r, "tabCount", 1)
        verify(r.currentTab.showsStart)
    }

    // ---------------------------------------------------------------- private mode
    function test_privateTabsLeaveNoHistory() {
        const r = make()
        const before = r.store.historyCount
        r.showOverview()
        tryVerify(() => find(r, "tabOverview").progress > 0.95, 3000)
        pickMenu(r, find(r, "overviewGroups"), "groupMenu", 1)
        tryCompare(find(r, "tabOverview"), "privateGroup", true)
        verify(find(r, "overviewEmpty").visible)
        mouseClick(find(r, "overviewNew"))
        tryCompare(r, "overviewOpen", false)
        verify(r.currentPrivate)
        compare(find(r.currentTab, "privateTitle").text, "Private Browsing")
        r.openUrl("https://secret.example/plans")
        loaded(r)
        compare(r.currentTab.host, "secret.example")
        compare(r.store.historyCount, before)
        compare(r.store.suggest("secret").length, 0)
        // swiping within the private group does not wander into normal tabs
        compare(find(r, "addressBar").hasPrev, false)
        compare(find(r, "addressBar").hasNext, false)
    }

    // ---------------------------------------------------------------- staying alive
    function test_backgroundRestsThePagesAndEndsPrivateBrowsing() {
        const r = make()
        r.newTab("https://secret.example/plans", true, true)
        loaded(r)
        compare(r.tabCount, 3)
        r.selectTab(0)
        r.beginEditing()
        settledEdit(r)
        r.enterBackground()                       // what closing the window does when the engine stays
        compare(r.inBackground, true)
        compare(r.editing, false)
        compare(r.tabCount, 2)                    // the private tab ended with the window
        compare(r.currentIndex, 0)
        verify(!r.tabItems[0].visible)
        verify(!r.tabItems[0].current)
        tryCompare(r.tabItems[0].engine, "rested", "frozen")      // the page on screen is kept as it is
        compare(r.tabItems[1].engine.rested, "")                  // a start page has nothing to rest
        // the picture of the page for the next cold start
        compare(BrowserEnv.snapshotUrl, "https://orchard.example/pruning-in-march")
        verify(BrowserEnv.snapshotSource !== "")

        r.leaveBackground()                       // the launcher asked for the window again
        compare(r.inBackground, false)
        verify(r.tabItems[0].visible)
        verify(r.tabItems[0].current)
        compare(r.tabItems[0].engine.rested, "")
        compare(r.currentTab.url, "https://orchard.example/pruning-in-march")
        BrowserEnv.clearSnapshot()
        compare(BrowserEnv.snapshotUrl, "")
    }

    function test_backgroundDropsOtherLoadedTabs() {
        const r = make()
        r.newTab("https://harbor.example/tides", false, true)
        loaded(r)
        r.enterBackground()
        tryCompare(r.tabItems[2].engine, "rested", "frozen")
        compare(r.tabItems[0].engine.rested, "discarded")
        // on a start page there is no page picture to keep
        r.leaveBackground()
        r.selectTab(1)
        verify(r.currentTab.showsStart)
        r.enterBackground()
        compare(BrowserEnv.snapshotUrl, "")
        r.leaveBackground()
    }

    function test_longInTheBackgroundDropsThePageAndShowsItsPicture() {
        const r = make()
        r.enterBackground()
        tryCompare(r.tabItems[0].engine, "rested", "frozen")
        BrowserEnv.dropPagesRequested()           // what the engine does after ten idle minutes
        compare(r.tabItems[0].engine.rested, "discarded")
        verify(r.tabItems[0].pictureShown)        // the picture of this page covers the reload
        r.leaveBackground()
        verify(find(r.tabItems[0], "lastPagePicture").visible)
        loaded(r)
        tryCompare(r.tabItems[0], "pictureShown", false, 3000)
        BrowserEnv.clearSnapshot()
        // while the window is there, nothing is dropped
        BrowserEnv.dropPagesRequested()
        compare(r.tabItems[0].engine.rested, "")
    }

    function test_nothingLoadsWhileStartedInTheBackground() {
        const path = BrowserEnv.dataDir + "/tabs-bg-" + Date.now() + ".json"
        const r1 = persistComp.createObject(tc, { storagePath: path })
        verify(r1)
        wait(250)
        r1.openUrl("https://kiln.example/")
        loaded(r1)
        r1.destroy()
        wait(100)

        // as with --background: built, but no window yet
        const r2 = persistComp.createObject(tc, { storagePath: path, inBackground: true })
        verify(r2)
        wait(400)
        compare(r2.tabCount, 1)
        verify(!r2.currentTab.started)
        compare(r2.currentTab.url, "https://kiln.example/")      // it knows its page
        r2.leaveBackground()
        tryVerify(() => r2.currentTab.started, 2000)
        loaded(r2)
        compare(r2.currentTab.url, "https://kiln.example/")
        r2.destroy()
    }

    function test_restoredTabShowsItsPictureUntilThePageIsBack() {
        const path = BrowserEnv.dataDir + "/tabs-pic-" + Date.now() + ".json"
        const r1 = persistComp.createObject(tc, { storagePath: path })
        verify(r1)
        wait(250)
        r1.openUrl("https://kiln.example/")
        loaded(r1)
        r1.enterBackground()
        compare(BrowserEnv.snapshotUrl, "https://kiln.example/")
        r1.destroy()
        wait(100)

        const r2 = persistComp.createObject(tc, { storagePath: path, inBackground: true })
        verify(r2)
        wait(300)
        const picture = find(r2.currentTab, "lastPagePicture")
        verify(r2.currentTab.pictureShown)
        r2.leaveBackground()
        verify(picture.visible)                              // there with the first frame
        loaded(r2)
        tryCompare(r2.currentTab, "pictureShown", false, 3000)
        verify(!picture.visible)
        r2.destroy()
        BrowserEnv.clearSnapshot()
    }

    // ---------------------------------------------------------------- library, share, downloads
    function test_shareSheetAddsBookmarkAndReadingListItem() {
        const r = make()
        const url = r.currentTab.url
        verify(!r.store.isBookmarked(url))
        mouseClick(find(r, "shareButton"))
        sheetUp(find(r, "pageMenu"))
        mouseClick(find(r, "menuBookmark"))
        verify(r.store.isBookmarked(url))
        tryVerify(() => !find(r, "pageMenu").visible, 3000)
        tryCompare(find(r, "toastText"), "text", "Bookmark added")

        mouseClick(find(r, "shareButton"))
        sheetUp(find(r, "pageMenu"))
        mouseClick(find(r, "menuReading"))
        verify(r.store.isInReadingList(url))
    }

    function test_librarySwipeToDeleteAndClear() {
        const r = make()
        mouseClick(find(r, "libraryButton"))
        sheetUp(find(r, "librarySheet"))
        const n = r.store.bookmarks.length
        const list = find(r, "libraryList_bookmarks")
        verify(list)
        tryVerify(() => find(list, "libraryRow0") !== null, 2000)
        find(list, "libraryRow0").trigger("delete")
        tryVerify(() => r.store.bookmarks.length === n - 1, 2000)

        // History section: search narrows, clear empties it
        mouseClick(find(find(r, "librarySections"), "segment2"))
        const hist = find(r, "libraryList_history")
        tryVerify(() => hist.visible && hist.count > 0, 2000)
        const page = find(r, "library_history")
        page.query = "orchard"
        tryVerify(() => page.count > 0 && page.count < r.store.historyCount, 2000)
        page.query = ""
        const clr = find(page, "libraryClear")
        const sheet = find(page, "clearSheet")
        wait(300)
        mouseClick(clr)
        tryVerify(() => sheet.presented, 2000)
        wait(600)
        mouseClick(find(sheet, "action3"))                 // All History
        tryCompare(r.store, "historyCount", 0)
        verify(find(page, "libraryEmpty").visible)
    }

    function test_libraryClearTodayKeepsOlderDays() {
        const r = make()
        r.store.seedMock()                                  // fixed clock: 14 March 2026, 12:00 UTC
        const before = r.store.historyEntries()
        const today = before.filter((e) => e.section === "Today").length
        verify(today > 0 && today < before.length)
        r.library.show(2)
        const sheetItem = find(r, "librarySheet")
        sheetUp(sheetItem)
        const page = find(r, "library_history")
        tryVerify(() => page.visible && page.count === before.length, 2000)
        // rows carry the site plate and the time
        const row0 = find(page, "libraryRow0")
        verify(find(row0, "historyPlate").visible)
        verify(find(row0, "rowValue").text !== "")
        const sheet = find(page, "clearSheet")
        mouseClick(find(page, "libraryClear"))
        tryVerify(() => sheet.presented, 2000)
        wait(600)
        mouseClick(find(sheet, "action1"))                 // Today
        tryCompare(r.store, "historyCount", before.length - today)
        verify(r.store.historyEntries().every((e) => e.section !== "Today"))
        tryCompare(page, "count", before.length - today)
    }

    function test_libraryHistoryMenuOpensAPrivateTab() {
        const r = make()
        r.store.seedMock()
        const before = r.store.historyCount
        r.library.show(2)
        sheetUp(find(r, "librarySheet"))
        const page = find(r, "library_history")
        tryVerify(() => find(page, "libraryRow0") !== null, 2000)
        const url = r.store.historyEntries()[0].url
        const row = find(page, "libraryRow0")
        mousePress(row, 150, 20)
        wait(1000)
        mouseRelease(row, 150, 20)
        wait(400)
        const item = find(page, "menuItem1")
        verify(item)
        compare(rowText(item), "Open in Private Tab")
        mouseClick(item)
        tryVerify(() => !find(r, "librarySheet").presented, 2000)
        verify(r.currentPrivate)
        loaded(r)
        compare(r.currentTab.url, url)
        compare(r.store.historyCount, before)            // private: not recorded
    }

    function test_downloadsRowAndMenuRow() {
        const r = make()
        mouseClick(find(r, "libraryButton"))
        const sheet = find(r, "librarySheet")
        sheetUp(sheet)
        const row = find(find(r, "library_bookmarks"), "librarySpecial_downloads")
        verify(row)
        tryVerify(() => row.visible, 2000)
        mouseClick(row)
        tryCompare(sheet, "section", 3)
        verify(find(sheet, "libraryBack").visible)
        verify(!find(sheet, "librarySections").visible)
        mouseClick(find(sheet, "libraryBack"))
        tryCompare(sheet, "section", 0)
    }

    function test_libraryOpensABookmark() {
        const r = make()
        r.showToast("x")
        mouseClick(find(r, "libraryButton"))
        sheetUp(find(r, "librarySheet"))
        tryVerify(() => find(r, "libraryRow2") !== null, 2000)
        mouseClick(find(find(r, "libraryList_bookmarks"), "libraryRow2"), 150, 20)
        tryVerify(() => !find(r, "librarySheet").presented, 2000)
        loaded(r)
        compare(r.currentTab.url, "https://harbor.example/tides")
    }

    function test_downloadsGoToTheDownloadsFolder() {
        const r = make()
        const n = r.store.downloads.length
        const b = find(r.currentTab, "mockDownload")
        verify(b)
        r.currentTab.engine.flickable.contentY = b.mapToItem(r.currentTab.engine.flickable.contentItem, 0, 0).y - 300
        wait(50)
        mouseClick(b)
        tryCompare(r.store.downloads, "length", n + 1)
        const d = r.store.downloads[0]
        verify(d.path.startsWith(BrowserEnv.downloadsDir))
        compare(d.name, "pruning-in-march.txt")
        tryVerify(() => find(r, "toastText").text.indexOf("Downloaded") === 0, 1000)
    }

    // A downloaded AppImage offers to become an app; one built for PCs is explained instead.
    function test_downloadedAppImageOffersInstall() {
        const r = make()
        r._downloaded("Tune.AppImage", "/nonexistent/Downloads/Tune.AppImage", 1000, true)
        const alert = find(r, "installAlert")
        tryVerify(() => alert.presented, 2000)
        compare(alert.title, "Install “Tune”?")
        compare(alert.actions.length, 2)
        alert.triggered(1)
        tryCompare(AppImageApps, "installing", true, 1000)
        tryCompare(AppImageApps, "installing", false, 5000)
        tryVerify(() => find(r, "toastText").text === "Tune is on your Home Screen.", 2000)
        alert.dismiss()
        tryVerify(() => !alert.presented, 2000)

        r._downloaded("Maps-x86_64.AppImage", "/nonexistent/Downloads/Maps-x86_64.AppImage", 1000, true)
        tryVerify(() => alert.presented, 2000)
        compare(alert.title, "This App Can’t Run on This Phone")
        verify(alert.message.indexOf("built for x86-64 PCs") >= 0, alert.message)
        compare(alert.actions.length, 1)
        alert.dismiss()
    }

    function test_privateDownloadsStayOutOfTheLibrary() {
        const r = make()
        const n = r.store.downloads.length
        r._downloaded("secret.txt", "/tmp/secret.txt", 10, true)
        compare(r.store.downloads.length, n)
        tryVerify(() => find(r, "toastText").text.indexOf("Downloaded") === 0, 1000)
        r._downloaded("plain.txt", "/tmp/plain.txt", 10, false)
        compare(r.store.downloads.length, n + 1)
    }

    // ---------------------------------------------------------------- reader
    function test_readerAvailableOnAnArticle() {
        const r = make()
        const icon = find(r, "readerButtonIcon")
        const pill = find(r, "pillCurrent")
        // A fresh load: "Reader Available" replaces the host, then the host returns.
        r.currentTab.reload()
        tryVerify(() => r.currentTab.loading, 1000)
        verify(!icon.available)
        tryVerify(() => icon.available, 3000)
        compare(find(pill, "pillNote").text, "Reader Available")
        tryVerify(() => find(pill, "pillNote").opacity > 0.99, 1000)
        tryVerify(() => find(pill, "pillNote").opacity < 0.01, 3500)
        compare(pill.host, "orchard.example")
        // Tap the reader glyph: the reader view shows the article.
        mouseClick(find(r, "addressPill"), 20, 22)
        const reader = find(r.currentTab, "readerView")
        tryVerify(() => r.currentTab.readerShown && reader.opacity > 0.99, 2000)
        compare(find(reader, "readerTitle").text, "Pruning In March")
        verify(find(reader, "readerByline").text.indexOf("min read") > 0)
        verify(find(reader, "readerBlock0") !== null)
        verify(icon.active)
        // Leave again.
        mouseClick(find(r, "addressPill"), 20, 22)
        tryVerify(() => !r.currentTab.readerShown && reader.opacity < 0.01, 2000)
    }

    function test_readerThemesPersist() {
        const r = make()
        tryVerify(() => r.currentTab.readerAvailable, 3000)
        r.toggleReader()
        const reader = find(r.currentTab, "readerView")
        tryVerify(() => reader.opacity > 0.99, 2000)
        const before = String(reader.background)
        // Page menu -> Reader Appearance -> Sepia.
        r.addressBar.shareClicked()
        const menu = find(r, "pageMenu")
        sheetUp(menu)
        verify(find(menu, "menuReaderAppearance").visible)
        compare(find(menu, "menuReader").title, "Hide Reader")
        // The row sits below the medium detent with the Kit's row metrics: pull the sheet up first.
        menu.setDetent("large")
        sheetUp(menu)
        mouseClick(find(menu, "menuReaderAppearance"))
        const look = find(r, "readerAppearance")
        sheetUp(look)
        const sepia = find(look, "readerTheme_sepia").children[0]
        wait(500)                                       // not a double click with the menu row
        mouseClick(sepia)
        tryCompare(r, "readerTheme", "sepia")
        verify(String(reader.background) !== before)
        compare(String(reader.background), String("#f8f1e3"))
        compare(r.store.setting("browser.reader.theme"), "sepia")
        // Text size and font.
        const size = reader.bodySize
        mouseClick(find(look, "readerLarger"))
        tryVerify(() => reader.bodySize > size, 1000)
        compare(r.store.setting("browser.reader.size"), 5)
        mouseClick(find(find(look, "readerFont"), "segment1"))
        tryVerify(() => reader.serif, 1000)
        compare(r.store.setting("browser.reader.font"), "serif")
    }

    function test_noReaderOnTheStartPageOrAListPage() {
        const r = make()
        r.selectTab(1)
        verify(r.currentTab.showsStart)
        verify(!r.currentTab.readerAvailable)
        verify(!find(r, "readerButtonIcon").available)
        r.selectTab(0)
        r.openUrl("https://kiln.example/")             // a home page: links, two paragraphs
        loaded(r)
        wait(50)
        verify(!r.currentTab.readerAvailable)
        r.toggleReader()
        verify(!r.currentTab.readerShown)
        // Tapping the plain page glyph opens the page menu instead.
        mouseClick(find(r, "addressPill"), 20, 22)
        sheetUp(find(r, "pageMenu"))
        verify(!find(find(r, "pageMenu"), "menuReader").visible)
    }

    function test_readerLinksNavigateAndLeaveTheReader() {
        const r = make()
        tryVerify(() => r.currentTab.readerAvailable, 3000)
        r.toggleReader()
        tryVerify(() => r.currentTab.readerShown, 1000)
        r.currentTab.readerView.linkActivated("https://orchard.example/grafting")
        verify(!r.currentTab.readerActive)
        loaded(r)
        compare(r.currentTab.url, "https://orchard.example/grafting")
    }

    // ---------------------------------------------------------------- tab persistence (B8)
    Component {
        id: persistComp
        BrowserRoot {
            width: 393
            height: 807
            restoreTabs: true
            initialTabs: [""]
            barLayout: "bottom"
        }
    }

    function test_tabsAreRestoredLazily() {
        const path = BrowserEnv.dataDir + "/tabs-" + Date.now() + ".json"
        const r1 = persistComp.createObject(tc, { storagePath: path })
        verify(r1)
        wait(250)
        compare(r1.tabCount, 1)
        r1.openUrl("https://kiln.example/")
        loaded(r1)
        r1.newTab("https://harbor.example/tides", false, true)
        loaded(r1)
        r1.newTab("", false, false)                          // a start page tab
        r1.newTab("https://secret.example/plans", true, false)
        r1.selectTab(1)
        compare(r1.tabCount, 4)
        r1.destroy()                                         // saves on the way out
        wait(100)

        const r2 = persistComp.createObject(tc, { storagePath: path })
        verify(r2)
        wait(250)
        compare(r2.tabCount, 3)                              // the private tab is gone
        compare(r2.currentIndex, 1)
        tryVerify(() => r2.currentTab.started, 2000)
        loaded(r2)
        compare(r2.currentTab.url, "https://harbor.example/tides")
        verify(r2.tabItems[2].showsStart)
        // the first tab knows its page but has not loaded it
        const first = r2.tabItems[0]
        compare(first.host, "kiln.example")
        verify(!first.started)
        verify(first.displayTitle !== "" && first.displayTitle !== "Start Page")
        r2.selectTab(0)
        tryVerify(() => first.started, 2000)
        loaded(r2)
        compare(r2.currentTab.host, "kiln.example")
        r2.destroy()
        wait(100)
    }

    function test_linkTabsOpenNextToTheirOpener() {
        const r = make()
        compare(r.currentIndex, 0)
        r.currentTab.engine.newTabRequested("https://kiln.example/")
        compare(r.tabCount, 3)
        compare(r.currentIndex, 1)
        loaded(r)
        compare(r.currentTab.host, "kiln.example")
        verify(r.tabItems[2].showsStart)                    // the start page tab moved right
        // "+"-style new tabs still go to the end
        r.newTab("", false, true)
        compare(r.currentIndex, 3)
    }

    // ---------------------------------------------------------------- find, text size, desktop site (B9)
    function test_findOnPage() {
        const r = make()
        r.addressBar.shareClicked()
        const menu = find(r, "pageMenu")
        sheetUp(menu)
        mouseClick(find(menu, "menuFind"))
        tryCompare(r, "findActive", true)
        const fb = find(r, "findBar")
        tryVerify(() => fb.opacity > 0.99 && find(r, "addressBar").opacity < 0.01, 2000)
        tryVerify(() => find(fb, "findField").activeFocus, 2000)
        typeText("the")
        const engine = r.currentTab.engine
        tryVerify(() => engine.findMatches > 2, 2000)
        compare(find(fb, "findCount").text, "1 of " + engine.findMatches)
        mouseClick(find(fb, "findNext"))
        compare(engine.findCurrent, 2)
        mouseClick(find(fb, "findPrevious"))
        wait(400)
        mouseClick(find(fb, "findPrevious"))
        compare(engine.findCurrent, engine.findMatches)   // wraps around
        keyClick(Qt.Key_A, Qt.ControlModifier)
        typeText("zzzz")
        tryCompare(engine, "findMatches", 0)
        compare(find(fb, "findCount").text, "No matches")
        mouseClick(find(fb, "findDone"))
        tryCompare(r, "findActive", false)
        tryVerify(() => find(r, "addressBar").opacity > 0.99, 2000)
    }

    function test_textSizeAndDesktopSiteArePerHost() {
        const r = make()
        const engine = r.currentTab.engine
        const para = find(engine, "mockPara0")
        const size = para.font.pixelSize
        r.addressBar.shareClicked()
        const menu = find(r, "pageMenu")
        sheetUp(menu)
        compare(find(menu, "textZoomLabel").text, "100 %")
        mouseClick(find(menu, "textLarger"))
        tryCompare(find(menu, "textZoomLabel"), "text", "115 %")
        wait(400)
        mouseClick(find(menu, "textLarger"))
        tryCompare(find(menu, "textZoomLabel"), "text", "125 %")
        compare(r.store.setting("browser.zoom.orchard.example"), 1.25)
        tryCompare(engine, "zoomFactor", 1.25)
        verify(para.font.pixelSize > size)
        // Desktop site for this host only.
        mouseClick(find(menu, "menuDesktop"))
        tryVerify(() => !menu.presented, 2000)
        tryCompare(engine, "desktopMode", true)
        loaded(r)
        verify(find(engine, "mockDesktop").visible)
        compare(r.store.setting("browser.desktop.orchard.example"), true)
        r.openUrl("https://kiln.example/")
        loaded(r)
        compare(engine.desktopMode, false)
        compare(engine.zoomFactor, 1)
        r.openUrl("https://orchard.example/grafting")
        loaded(r)
        compare(engine.desktopMode, true)
        compare(engine.zoomFactor, 1.25)
        r.store.setSetting("browser.zoom.orchard.example", 1)
        r.store.setSetting("browser.desktop.orchard.example", false)
    }

    function test_backListGoesSeveralStepsBack() {
        const r = make()
        r.openUrl("https://kiln.example/")
        loaded(r)
        r.openUrl("https://harbor.example/tides")
        loaded(r)
        r.openUrl("https://atlas.example/")
        loaded(r)
        const back = r.currentTab.backList
        compare(back.length, 3)
        compare(back[0].url, "https://harbor.example/tides")     // nearest first
        compare(back[2].url, "https://orchard.example/pruning-in-march")
        const button = find(r, "backButton")
        mousePress(button)
        wait(1000)
        mouseRelease(button)
        const menu = find(r, "historyMenu")
        tryVerify(() => menu.presented, 2000)
        compare(rowText(find(menu, "menuItem0")), "Tides · harbor.example")
        wait(400)
        mouseClick(find(menu, "menuItem1"))                        // two steps back: kiln
        loaded(r)
        compare(r.currentTab.host, "kiln.example")
        compare(r.currentTab.forwardList.length, 2)
        compare(r.currentTab.forwardList[0].url, "https://harbor.example/tides")
        // forward list from the forward button
        const fwd = find(r, "forwardButton")
        wait(400)
        mousePress(fwd)
        wait(1000)
        mouseRelease(fwd)
        tryVerify(() => menu.presented, 2000)
        wait(400)
        mouseClick(find(menu, "menuItem1"))
        loaded(r)
        compare(r.currentTab.host, "atlas.example")
    }

    // ---------------------------------------------------------------- compact layout
    function makeCompact() {
        const r = createTemporaryObject(compactComp, tc)
        verify(r)
        wait(250)
        tryVerify(() => !r.currentTab.loading, 4000)
        return r
    }

    function test_compactIsTheDefaultLayout() {
        const r = makeCompact()
        compare(r.barLayout, "compact")
        const bar = find(r, "addressBar")
        const more = find(r, "moreButton")
        const back = find(r, "backButton")
        verify(more && more.visible)
        verify(back && back.visible)
        verify(!find(bar, "toolbar").visible)
        // One row: back | capsule | more, all on one line.
        const pill = find(r, "addressPill")
        compare(pill.height, 48)
        compare(back.y, pill.y)
        verify(back.x + back.width < pill.x && pill.x + pill.width < more.x)
        // Editing: the capsule widens and the suggestions end at its top edge.
        mouseClick(pill)
        settledEdit(r)
        tryVerify(() => back.opacity < 0.01 && more.opacity < 0.01, 2000)
        const sugg = find(r, "suggestions")
        compare(Math.round(sugg.mapToItem(r, 0, sugg.height).y), Math.round(pill.mapToItem(r, 0, 0).y))
        mouseClick(find(r, "addressCancel"))
        tryCompare(r, "editing", false)
    }

    function test_compactMoreMenuAndLayoutSwitch() {
        const r = makeCompact()
        const menu = find(r, "pageMenu")
        mouseClick(find(r, "moreButton"))
        sheetUp(menu)
        verify(find(menu, "menuNavigation").visible)
        compare(find(menu, "menuTabs").value, "2")
        mouseClick(find(menu, "menuTabs"))
        tryVerify(() => r.overviewOpen, 2000)
        r.hideOverview()
        tryVerify(() => !menu.presented, 2000)
        wait(400)
        // Switch to the bottom layout: the toolbar returns, the more button goes.
        mouseClick(find(r, "moreButton"))
        sheetUp(menu)
        const row = find(menu, "layoutBottom")
        row.clicked()
        tryCompare(r, "barLayout", "bottom")
        compare(r.store.setting("browser.layout"), "bottom")
        verify(find(r, "moreButton") === null)
        verify(find(find(r, "addressBar"), "toolbar").visible)
        compare(find(r, "addressPill").height, 44)
        // Top: the field under the top edge, the toolbar at the bottom, the page between them.
        find(menu, "layoutTop").clicked()
        tryCompare(r, "barLayout", "top")
        verify(find(r, "moreButton") === null)
        const pill = find(r, "addressPill")
        verify(pill.mapToItem(r, 0, 0).y >= KitTheme.safeTop)
        verify(pill.mapToItem(r, 0, 0).y < KitTheme.safeTop + 20)
        const toolbar = find(find(r, "addressBar"), "toolbar")
        tryVerify(() => toolbar.visible && toolbar.mapToItem(r, 0, toolbar.height).y > r.height - 40, 2000)
        compare(find(r, "tabLayer").y, find(r, "addressBar").topStripHeight)
        menu.dismiss()
        tryVerify(() => !menu.presented, 2000)
        wait(400)
        mouseClick(pill)
        settledEdit(r)
        const sugg = find(r, "suggestions")
        verify(sugg.y >= pill.mapToItem(r, 0, pill.height).y)
        mouseClick(find(r, "addressCancel"))
        tryCompare(r, "editing", false)
        r.setBarLayout("compact")
        tryCompare(r, "barLayout", "compact")
        verify(find(r, "moreButton") !== null)
    }

    function test_compactBackButtonAndMinimise() {
        const r = makeCompact()
        const back = find(r, "backButton")
        verify(!r.currentTab.canGoBack)
        r.openUrl("https://orchard.example/grafting")
        loaded(r)
        tryVerify(() => r.currentTab.canGoBack, 2000)
        const url = r.currentTab.url
        mouseClick(back)
        loaded(r)
        verify(r.currentTab.url !== url)
        // Minimised: the side buttons are gone, the strip is the collapsed height.
        const f = r.currentTab.engine.flickable
        f.contentY = 200
        tryVerify(() => r.barCollapse > 0.99, 2000)
        verify(!back.visible)
        compare(Math.round(r.barHeight), Math.round(r.collapsedBarHeight))
    }

    // ---------------------------------------------------------------- web engine integration
    function test_certificateErrorShowsTheInterstitial() {
        const r = make()
        r.openUrl("https://untrusted.example/login")
        const warn = find(r.currentTab, "certificateWarning")
        tryVerify(() => warn.shown, 2000)
        verify(warn.visible)
        verify(find(warn, "certTitle").text.indexOf("not private") > 0)
        verify(find(warn, "certMessage").text.indexOf("untrusted.example") === 0)
        // Go Back returns to the previous page and leaves the warning.
        mouseClick(find(warn, "certGoBack"))
        tryVerify(() => !warn.shown, 1000)
        loaded(r)
        compare(r.currentTab.host, "orchard.example")
        // Details -> Visit this website loads the page after all.
        r.openUrl("https://untrusted.example/login")
        tryVerify(() => warn.shown, 2000)
        verify(!find(warn, "certVisit").visible)
        mouseClick(find(warn, "certDetails"))
        tryVerify(() => find(warn, "certVisit").visible, 1000)
        verify(find(warn, "certDescription").text.length > 0)
        wait(500)                                       // not a double click with "Show Details"
        mouseClick(find(warn, "certVisit"))
        tryVerify(() => !warn.shown, 1000)
        tryVerify(() => r.currentTab.engine.title === "Login", 3000)
        loaded(r)
    }

    function test_permissionAlertIsRememberedPerHost() {
        const r = make()
        const alert = find(r, "permissionAlert")
        r.openUrl("https://lumen.example/near-me")
        tryVerify(() => alert.presented, 3000)
        compare(alert.title, "“lumen.example” would like to use your location")
        tryVerify(() => find(alert, "alertAction1") !== null && find(alert, "alertAction1").visible, 1000)
        mouseClick(find(alert, "alertAction1"))          // Allow
        tryVerify(() => !alert.presented, 1000)
        compare(r.currentTab.engine.locationState, "allow")
        compare(r.store.permission("lumen.example", "location"), "allow")
        // A second visit is answered from memory: no alert.
        r.openUrl("https://lumen.example/near-me/cafes")
        tryVerify(() => r.currentTab.engine.locationState === "allow", 3000)
        verify(!alert.presented)
        // Don't Allow on another host is remembered too.
        r.openUrl("https://atlas.example/near-me")
        tryVerify(() => alert.presented, 3000)
        mouseClick(find(alert, "alertAction0"))
        tryVerify(() => r.currentTab.engine.locationState === "deny", 1000)
        compare(r.store.permission("atlas.example", "location"), "deny")
        r.store.clearPermissions()
    }

    function test_privateTabsDoNotRememberPermissions() {
        const r = make()
        r.newTab("", true, true)
        const alert = find(r, "permissionAlert")
        r.openUrl("https://kiln.example/near-me")
        tryVerify(() => alert.presented, 3000)
        mouseClick(find(alert, "alertAction1"))
        tryVerify(() => r.currentTab.engine.locationState === "allow", 1000)
        compare(r.store.permission("kiln.example", "location"), "")
    }

    function test_externalSchemesGoToOtherApps() {
        const r = make()
        const before = r.currentTab.url
        r.openUrl("tel:+15550100")
        tryVerify(() => find(r, "toastText").text === "Opening Phone", 1000)
        compare(r.currentTab.url, before)
        r.currentTab.load("tessera-settings://wifi")
        tryVerify(() => find(r, "toastText").text === "Opening Settings", 1000)
        compare(r.currentTab.url, before)
    }

    function test_forwardedLaunchOpensANewTab() {
        const r = make()
        const n = r.tabCount
        BrowserEnv.request("harbor.example/tides")      // what a second launch sends over the bus
        compare(r.tabCount, n + 1)
        compare(r.currentIndex, n)
        loaded(r)
        compare(r.currentTab.url, "https://harbor.example/tides")
    }

    function test_startPageShowsFavoritesAndOpensOne() {
        const r = make()
        r.selectTab(1)
        const grid = find(r.currentTab, "favoritesGrid")
        verify(grid.visible)
        tryVerify(() => find(grid, "favorite1") !== null, 1000)
        mouseClick(find(grid, "favorite1"))
        loaded(r)
        compare(r.currentTab.host, "kiln.example")
        verify(!r.currentTab.showsStart)
    }
}
