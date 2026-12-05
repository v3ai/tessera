import QtQuick
import QtTest
import Tessera.Core
import Tessera.HomeScreen
import "../qml/HomeLayout.js" as L

Item {
    id: root
    width: 393
    height: 851

    // Stand-in for the wallpaper the shell registers as Backdrops.wallpaper (set per test).
    Rectangle { id: wallStandIn; anchors.fill: parent; color: "#5a4fa0" }
    HomeScreen { id: home; anchors.fill: parent }
    SignalSpy { id: launchSpy; target: home; signalName: "launchRequested" }

    TestCase {
        name: "HomeScreen"
        when: windowShown

        readonly property string phone: "org.tessera.mock.phone"
        readonly property string photos: "org.tessera.mock.photos"
        readonly property string settings: "org.tessera.mock.settings"
        readonly property string clock: "org.tessera.mock.clock"

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            launchSpy.clear()
            home.notificationStore = null
            home.layoutModel.load()                  // back to the default layout (ephemeral)
            settle()
            home.goToPage(0)
            settle()
            tryVerify(itemsSettled, 3000)
            tryVerify(() => home.launchZoom < 0.001 && home.unlockProgress > 0.999, 3000)
        }
        function cleanup() {
            home.dismissTransient()
            home.closeFolder()
            AppWindowModel.closeAll()
            ShellState.reset()
            ShellState.editMode = false
            settle()
        }

        function settle() {
            wait(40)
            tryVerify(() => !home.pageAnimating && Math.abs(home.pagePosition - Math.round(home.pagePosition)) < 0.002, 3000)
        }
        function itemsSettled() {
            for (const s of home.slotList) {
                const d = home.delegateOf(s.key)
                if (!d) return false
                if (Math.abs(d.y - d.targetY) > 0.05 || Math.abs(d.x - d.targetX) > 0.05) return false
            }
            return true
        }
        function find(item, name) {
            if (item.objectName === name) return item
            const kids = item.children
            for (let i = 0; i < kids.length; ++i) {
                const f = find(kids[i], name)
                if (f) return f
            }
            return null
        }
        function center(appId) {
            const r = home.iconRect(appId)
            verify(r.width > 0, "icon visible: " + appId)
            return Qt.point(r.x + r.width / 2, r.y + r.height / 2)
        }
        function tapIcon(appId) {
            const c = center(appId)
            mouseClick(root, c.x, c.y)
        }
        // Wait until a press at (x, y) (root coordinates) lands on `key`: after a widget is added
        // the icons it displaced spring out of its cells and still take a touch there for a moment.
        function waitForHit(key, x, y) {
            tryVerify(() => home.hit(home.mapFromItem(root, x, y)) === key, 5000,
                      "a press lands on " + key + ", not " + home.hit(home.mapFromItem(root, x, y)))
        }
        // The rect of an item in root coordinates once the home screen is at rest: adding a widget
        // springs the pager to its page (a press while it moves only catches the page) and the grid
        // into its new layout. A fixed wait is too short on a loaded machine.
        function settledRect(item) {
            let prev = null
            tryVerify(function () {
                const r = item.mapToItem(root, 0, 0, item.width, item.height)
                const same = prev !== null && Math.abs(r.x - prev.x) < 0.01 && Math.abs(r.y - prev.y) < 0.01
                             && r.width > 0 && Math.abs(r.width - prev.width) < 0.01
                prev = r
                // Two equal looks alone pass between two slow frames: also every item at its target.
                return same && !home.pagerMoving && !home.overlayUp && itemsSettled()
            }, 5000 * Session.timeoutScale, "the home screen settles")
            return item.mapToItem(root, 0, 0, item.width, item.height)
        }
        function drag(x0, y0, x1, y1, steps, release, delay) {
            mousePress(root, x0, y0)
            for (let i = 1; i <= steps; ++i) {
                mouseMove(root, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps)
                wait(delay === undefined ? 8 : delay)
            }
            if (release !== false) mouseRelease(root, x1, y1)
        }
        function longPress(appId) {
            const c = center(appId)
            mousePress(root, c.x, c.y)
            wait(650)
            return c
        }
        function enterEditMode() {
            ShellState.editMode = true
            wait(50)
        }
        function pageItems(p) { return home.layoutModel.layout.pages[p].map(i => i.id) }
        function twoPages() {
            home.addWidget("weather", "large")   // a 4x4 widget pushes the icons onto page 2
            wait(50)
            verify(home.layoutModel.pageCount >= 2)
            tryVerify(itemsSettled, 3000)
        }

        // ------------------------------------------------------------ launch + geometry
        function test_tapIconLaunchesApp() {
            tapIcon(phone)
            compare(launchSpy.count, 1)
            compare(launchSpy.signalArguments[0][0], "org.tessera.mock.phone")
            compare(AppWindowModel.count, 1)
            compare(ShellState.foregroundAppId, "org.tessera.mock.phone")
            compare(ShellState.launchingAppId, "org.tessera.mock.phone")
            verify(ShellState.launchOrigin.width > 0)
        }

        function test_repeatTapWhileLaunchingIsIgnored() {
            tapIcon(phone)
            compare(launchSpy.count, 1)
            const origin = ShellState.launchOrigin
            tapIcon(phone)
            compare(launchSpy.count, 1)
            compare(ShellState.launchOrigin, origin)
        }

        function test_tapGridIconLaunchesApp() {
            tapIcon(photos)
            compare(launchSpy.count, 1)
            compare(ShellState.launchingAppId, photos)
        }

        function test_iconRectForCloseZoom() {
            compare(Registry.object("homescreen"), home)
            tapIcon(phone)
            const r = home.iconRect(phone)
            verify(r.width > 0)
            compare(r, ShellState.launchOrigin)
            compare(home.iconRect("org.example.not-installed").width, 0)
        }

        function test_gridAndDockGeometry() {
            const dock = home.layoutModel.layout.dock
            compare(dock.length, 4)
            compare(dock.map(d => d.appId), [phone, "org.tessera.mock.messages", "org.tessera.mock.browser", "org.tessera.mock.camera"])
            // reference grid on 393 x 851: 60 pt icons, left edges 31.5 + 90 c, rows from y 72, 98 pt apart
            const a = home.iconRect(photos), b = home.iconRect(settings)
            compare(a.width, 60)
            compare(a.height, 60)
            fuzzyCompare(a.x, 31.5, 0.5)
            fuzzyCompare(a.y, 72, 0.5)
            fuzzyCompare(b.x - a.x, 90, 0.5)
            fuzzyCompare(a.y, b.y, 0.05)
            const row2 = home.iconRect(home.layoutModel.layout.pages[0][4].appId)
            fuzzyCompare(row2.x, 31.5, 0.5)
            fuzzyCompare(row2.y, 170, 0.5)
            // dock platter 12 pt from the sides and the bottom, 92 pt tall; icons on the grid columns
            const p = find(home, "dock")
            verify(p.visible)
            fuzzyCompare(p.x, 12, 0.5)
            fuzzyCompare(p.width, 369, 0.5)
            fuzzyCompare(p.y, 747, 0.5)
            fuzzyCompare(p.height, 92, 0.5)
            for (let i = 0; i < 4; ++i) {
                const r = home.iconRect(dock[i].appId)
                fuzzyCompare(r.x, 31.5 + 90 * i, 0.5)
                fuzzyCompare(r.y, 763, 0.5)
            }
            // the page control sits between the sixth row and the dock
            const pc = find(home, "pageControl")
            fuzzyCompare(pc.y, 700, 0.5)
            fuzzyCompare(pc.height, 30, 0.5)
            verify(home.gridY0 + 5 * home.rowH + home.iconSize < pc.y)
        }

        function test_largeWidgetIsTallerThanWide() {
            home.addWidget("weather", "large")
            wait(50)
            const s = home.slotList.find(x => x.item.type === "widget")
            const f = find(home.delegateOf(s.key), "widgetHost")
            fuzzyCompare(f.width, 338, 0.5)
            fuzzyCompare(f.height, 354, 0.5)
            verify(f.height > f.width)
        }

        function test_dockSpreadsFewerIcons() {
            // two apps in the dock sit at 1/4 and 3/4 of the platter
            const l = L.clone(home.layoutModel.layout)
            const moved = l.dock.splice(2, 2)
            for (const m of moved) l.pages[0].push(m)
            home.layoutModel.commit(L.normalize(l))
            tryVerify(itemsSettled, 3000)
            const p = find(home, "dock")
            const r0 = home.iconRect(l.dock[0].appId), r1 = home.iconRect(l.dock[1].appId)
            fuzzyCompare(r0.x + 30, 12 + 369 * 0.25, 0.5)
            fuzzyCompare(r1.x + 30, 12 + 369 * 0.75, 0.5)
            fuzzyCompare(p.width, 369, 0.5)                      // the platter keeps its width
        }

        // "+" and "Done" sit in the status band (the status bar steps aside in edit mode), clear of
        // the top row's remove badges, which they used to cover on the first and last columns.
        function test_editBarClearsRemoveBadges() {
            enterEditMode()
            const bar = find(home, "editBar")
            tryVerify(() => bar.opacity > 0.99 && Math.abs(bar.scale - 1) < 0.001)
            const plus = find(home, "addWidgetButton"), done = find(home, "doneButton")
            const pr = plus.mapToItem(root, 0, 0, plus.width, plus.height)
            const dr = done.mapToItem(root, 0, 0, done.width, done.height)
            fuzzyCompare(pr.y, (Theme.statusBarHeight - 32) / 2, 0.5)
            verify(pr.y + pr.height <= Theme.statusBarHeight, "inside the band: " + (pr.y + pr.height))
            fuzzyCompare(plus.height, 32, 0.5)
            fuzzyCompare(pr.x, 16, 0.5)
            fuzzyCompare(dr.x + dr.width, home.width - 16, 0.5)
            // the capsules stay inside the rounded display corners and off the camera cutout
            const R = Theme.displayCornerRadius, c = Theme.cutout
            for (const r of [pr, dr]) {
                if (c.width > 0) verify(r.x + r.width <= c.x || r.x >= c.x + c.width, "clear of the cutout")
                const ex = r.x < home.width / 2 ? r.x + r.height / 2 : r.x + r.width - r.height / 2
                const cxr = r.x < home.width / 2 ? R : home.width - R
                // the capsule end's outermost point towards the corner is inside the corner arc
                const dist = Math.hypot(ex - cxr, r.y + r.height / 2 - R) + r.height / 2
                if (R > 0) verify(dist <= R + 0.5, "inside the corner: " + dist)
            }
            // no remove badge of the first row is under either button
            for (const s of home.slotList) {
                const d = home.delegateOf(s.key)
                if (!d || d.isDock || d.page !== 0) continue
                const m = find(d, "minusBadge")
                if (!m || !m.visible) continue
                const br = m.mapToItem(root, 0, 0, m.width, m.height)
                for (const r of [pr, dr])
                    verify(br.y >= r.y + r.height || br.x >= r.x + r.width || br.x + br.width <= r.x,
                           s.key + " badge under a button")
            }
        }

        function test_iconRectTracksPaging() {
            twoPages()
            const onPage2 = home.layoutModel.layout.pages[1][0].appId
            compare(home.iconRect(onPage2).width, 0)           // not on the current page
            home.goToPage(1)
            settle()
            verify(home.iconRect(onPage2).width > 0)
            verify(home.iconRect(phone).width > 0)             // the dock stays
        }

        // ------------------------------------------------------------ paging
        function test_dragPagesAndSprings() {
            twoPages()
            compare(ShellState.homePage, 0)
            mousePress(root, 300, 300)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, 300 - i * 12, 300); wait(8) }
            // 1:1 tracking while the finger is down: ~120 pt of 393 pt
            verify(home.pagePosition > 0.2 && home.pagePosition < 0.4, "pos " + home.pagePosition)
            mouseRelease(root, 180, 300)
            settle()
            compare(ShellState.homePage, 1)
            compare(Math.round(home.pagePosition), 1)
            // a slow short drag snaps back
            drag(200, 300, 150, 300, 6, true, 60)
            wait(100)
            settle()
            compare(ShellState.homePage, 1)
            // drag right returns
            drag(100, 300, 300, 300, 10)
            settle()
            compare(ShellState.homePage, 0)
        }

        function test_pagerIsInterruptible() {
            twoPages()
            drag(330, 300, 60, 300, 6)           // flick to page 2, spring still running
            verify(home.pagePosition > 0.05)
            mousePress(root, 200, 400)           // catch it mid-flight
            const caught = home.pagePosition
            wait(120)
            fuzzyCompare(home.pagePosition, caught, 0.001)   // stopped under the finger
            mouseRelease(root, 200, 400)         // a tap while moving does not launch anything
            settle()
            compare(launchSpy.count, 0)
        }

        function test_swipePastLastPageOpensLibrary() {
            compare(ShellState.appLibraryOpen, false)
            drag(330, 300, 60, 300, 8)
            settle()
            compare(ShellState.appLibraryOpen, true)
            compare(home.pagePosition, home.layoutModel.pageCount)
            // and back
            drag(100, 300, 330, 300, 8)
            settle()
            compare(ShellState.appLibraryOpen, false)
        }

        function test_swipeRightOnFirstPageShowsToday() {
            drag(80, 300, 340, 300, 8)
            settle()
            compare(home.pagePosition, -1)
            compare(ShellState.homePage, 0)
            verify(find(home, "todayPage").visible)
            drag(330, 300, 60, 300, 8)
            settle()
            compare(home.pagePosition, 0)
        }

        function test_externalStateMovesPager() {
            twoPages()
            ShellState.homePage = 1
            settle()
            compare(Math.round(home.pagePosition), 1)
            ShellState.appLibraryOpen = true
            settle()
            compare(home.pagePosition, home.layoutModel.pageCount)
            ShellState.appLibraryOpen = false
            settle()
            compare(Math.round(home.pagePosition), ShellState.homePage)
        }

        function test_pageDotsFollowPaging() {
            twoPages()
            const dots = find(home, "pageDots")
            compare(dots.count, home.layoutModel.pageCount)       // one dot per home page (no Today dot)
            fuzzyCompare(dots.position, 0, 0.01)
            home.goToPage(1)
            settle()
            fuzzyCompare(dots.position, 1, 0.01)
            verify(home.dotsFace, "dots show after paging")
            tryVerify(() => find(home, "pageControl").faceProgress > 0.99)
            // a tap left of the current dot goes back a page
            const d0 = dots.mapToItem(root, dots.pitch * 0.5, dots.height / 2)
            mouseClick(root, d0.x, d0.y)
            settle()
            compare(ShellState.homePage, 0)
            // scrubbing along the dots jumps between pages
            const a = dots.mapToItem(root, dots.pitch * 0.5, dots.height / 2)
            const b = dots.mapToItem(root, dots.pitch * 1.5, dots.height / 2)
            drag(a.x, a.y, b.x, b.y, 6)
            settle()
            compare(ShellState.homePage, 1)
        }

        // ------------------------------------------------------------ page control (search / dots)
        function test_pillShowsSearchWhenIdle() {
            twoPages()
            const pc = find(home, "pageControl")
            tryVerify(() => !home.dotsFace, 3000)
            tryVerify(() => pc.faceProgress < 0.01, 3000)
            verify(find(home, "searchPill").opacity > 0.99)
            compare(find(home, "pageDots").opacity, 0)
            const c = pc.mapToItem(root, pc.width / 2, pc.height / 2)
            mouseClick(root, c.x, c.y)
            compare(ShellState.searchOpen, true)
        }

        function test_pillTurnsToDotsWhilePaging() {
            twoPages()
            tryVerify(() => !home.dotsFace, 3000)
            mousePress(root, 300, 400)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, 300 - i * 15, 400); wait(10) }
            verify(home.dotsFace, "dots while the finger pages")
            tryVerify(() => find(home, "pageControl").faceProgress > 0.5)
            mouseRelease(root, 210, 400)
            settle()
        }

        function test_pillReturnsAfterDelay() {
            twoPages()
            home.goToPage(1)
            settle()
            verify(home.dotsFace)
            wait(800)
            verify(home.dotsFace, "dots hold for 1.5 s after paging")
            tryVerify(() => !home.dotsFace, 2000)
            tryVerify(() => find(home, "searchPill").opacity > 0.99, 2000)
        }

        function test_singlePageNeverShowsDots() {
            compare(home.layoutModel.pageCount, 1)
            mousePress(root, 100, 400)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, 100 + i * 15, 400); wait(10) }
            compare(home.dotsFace, false)
            mouseRelease(root, 190, 400)
            settle()
            home.goToPage(0)
            settle()
            compare(home.dotsFace, false)
            verify(find(home, "searchPill").opacity > 0.99)
        }

        function test_editModeShowsDotsCapsule() {
            enterEditMode()
            const pc = find(home, "pageControl")
            verify(home.dotsFace)
            verify(pc.capsule)
            tryVerify(() => pc.faceProgress > 0.99)
            compare(find(home, "pageDots").count, 1)
            ShellState.editMode = false
            tryVerify(() => pc.faceProgress < 0.01)
        }

        // ------------------------------------------------------------ search
        function test_pullDownOpensSearch() {
            mousePress(root, 200, 300)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, 200, 300 + i * 12); wait(8) }
            verify(ShellState.searchProgress > 0.2, "progress " + ShellState.searchProgress)
            compare(ShellState.searchOpen, false)
            mouseMove(root, 200, 300 + 190); wait(120)
            mouseRelease(root, 200, 490)
            compare(ShellState.searchProgress, 0)
            compare(ShellState.searchOpen, true)
            ShellState.searchOpen = false
        }

        // A pull while a system overlay covers the home screen belongs to that overlay (the
        // Notification Center list overscrolling at its top used to open search underneath).
        function test_pullIgnoredWhileAnOverlayIsOpen() {
            const flags = ["ncOpen", "ccOpen", "powerMenuOpen", "switcherOpen"]
            for (let k = 0; k < flags.length; ++k) {
                ShellState[flags[k]] = true
                mousePress(root, 200, 300)
                for (let i = 1; i <= 8; ++i) { mouseMove(root, 200, 300 + i * 12); wait(8) }
                compare(ShellState.searchProgress, 0, flags[k] + " pull progress")
                mouseMove(root, 200, 300 + 190); wait(120)
                mouseRelease(root, 200, 490)
                compare(ShellState.searchOpen, false, flags[k] + " opened search")
                compare(ShellState.searchProgress, 0)
                ShellState[flags[k]] = false
                wait(30)
            }
            // and it works again once they are closed
            drag(200, 300, 200, 500, 8)
            compare(ShellState.searchOpen, true)
            ShellState.searchOpen = false
        }

        // Labels drawn on the wallpaper flip to dark ink (and a light drop) on light art.
        Item { id: lightStub; property bool lightArt: true }
        Item { id: darkStub; property bool lightArt: false }
        function test_labelsFlipOnLightWallpaper() {
            const saved = Backdrops.wallpaper
            Backdrops.wallpaper = darkStub
            compare(HomeInk.light, false)
            compare(HomeInk.primary, Theme.onWallpaper)
            Backdrops.wallpaper = lightStub
            compare(HomeInk.light, true)
            verify(HomeInk.primary.r < 0.3 && HomeInk.primary.a > 0.8, "dark primary ink")
            verify(HomeInk.shadow.r > 0.9, "light drop shadow")
            const dots = find(home, "pageDots")
            verify(dots, "page dots exist")
            Backdrops.wallpaper = darkStub
            compare(HomeInk.light, false)
            Backdrops.wallpaper = saved
        }

        function test_shortPullDoesNotOpenSearch() {
            drag(200, 300, 200, 340, 5)
            compare(ShellState.searchOpen, false)
            compare(ShellState.searchProgress, 0)
        }

        // A quick pull of 80 pt opens search on its speed, also when the fingertip rolls 2 pt back
        // up as it lifts; the same 80 pt pulled slowly and held does not.
        function test_quickPullOpensSearchDespiteRollBack() {
            mousePress(root, 200, 300)
            for (let i = 1; i <= 5; ++i) { mouseMove(root, 200, 300 + i * 16); wait(12) }
            mouseMove(root, 200, 378); wait(8)
            mouseRelease(root, 200, 378)
            compare(ShellState.searchOpen, true)
            compare(ShellState.searchProgress, 0)
            ShellState.searchOpen = false
            wait(50)
            mousePress(root, 200, 300)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, 200, 300 + i * 10); wait(40) }
            wait(150)
            mouseRelease(root, 200, 380)
            compare(ShellState.searchOpen, false)
        }

        function test_searchPillOpensSearch() {
            const pill = find(home, "searchPill")
            const c = pill.mapToItem(root, pill.width / 2, pill.height / 2)
            mouseClick(root, c.x, c.y)
            compare(ShellState.searchOpen, true)
            ShellState.searchOpen = false
        }

        // ------------------------------------------------------------ long press, edit mode
        function test_longPressShowsMenuWithHaptic() {
            const before = Haptics.eventCount
            longPress(photos)
            const menu = find(home, "contextMenu")
            verify(menu.open)
            tryVerify(() => menu.shown > 0.95)
            verify(find(menu, "menuAction_edit") !== null)
            verify(find(menu, "menuAction_remove") !== null)
            mouseRelease(root, 0, 0)
            compare(ShellState.editMode, false)
            verify(menu.open, "menu stays after the finger lifts")
            verify(Haptics.eventCount > before)
            compare(Haptics.lastEvent, "impact-medium")
        }

        function test_menuEditHomeScreenEntersEditMode() {
            longPress(photos)
            mouseRelease(root, 100, 100)
            const edit = find(home, "menuAction_edit")
            tryVerify(() => find(home, "contextMenu").shown > 0.95)
            const c = edit.mapToItem(root, edit.width / 2, edit.height / 2)
            mouseClick(root, c.x, c.y)
            compare(ShellState.editMode, true)
            compare(find(home, "contextMenu").open, false)
            tryVerify(() => find(home, "doneButton").visible)
            // Done leaves edit mode
            const done = find(home, "doneButton").mapToItem(root, 30, 14)
            mouseClick(root, done.x, done.y)
            compare(ShellState.editMode, false)
        }

        function test_menuDismissOnTapOutside() {
            longPress(photos)
            mouseRelease(root, 100, 100)
            const menu = find(home, "contextMenu")
            tryVerify(() => menu.shown > 0.9)
            mouseClick(root, 300, 700)
            compare(menu.open, false)
            compare(launchSpy.count, 0)
            compare(ShellState.editMode, false)
        }

        function test_longPressThenDragEntersEditModeAndLifts() {
            const c = longPress(photos)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, c.x + i * 12, c.y + i * 4); wait(10) }
            compare(ShellState.editMode, true)
            compare(find(home, "contextMenu").open, false)
            compare(home.dragKey, "app:" + photos)
            mouseRelease(root, c.x + 96, c.y + 32)
            compare(home.dragKey, "")
        }

        function test_removeAppFromMenu() {
            longPress(photos)
            mouseRelease(root, 100, 100)
            tryVerify(() => find(home, "contextMenu").shown > 0.95)
            const rm = find(home, "menuAction_remove")
            const c = rm.mapToItem(root, rm.width / 2, rm.height / 2)
            mouseClick(root, c.x, c.y)
            const dlg = find(home, "removeConfirm")
            verify(dlg.open)
            tryVerify(() => dlg.shown > 0.95)
            const ok = find(dlg, "confirm_confirm")
            const o = ok.mapToItem(root, ok.width / 2, ok.height / 2)
            mouseClick(root, o.x, o.y)
            tryVerify(() => home.iconRect(photos).width === 0)
            verify(home.layoutModel.hidden().indexOf(photos) >= 0)
            verify(home.layoutModel.appIds().indexOf(photos) < 0)
            // the next icon moved up into the freed slot
            verify(home.iconRect(settings).width > 0)
        }

        // Ordinary apps only leave the home screen; the dialog's "Delete App" row (AppImages,
        // which can be uninstalled) appears only when extraText is set and reports separately.
        function test_removeDialogDeleteChoice() {
            longPress(photos)
            mouseRelease(root, 100, 100)
            tryVerify(() => find(home, "contextMenu").shown > 0.95)
            const rm = find(home, "menuAction_remove")
            const c = rm.mapToItem(root, rm.width / 2, rm.height / 2)
            mouseClick(root, c.x, c.y)
            const dlg = find(home, "removeConfirm")
            tryVerify(() => dlg.shown > 0.95)
            compare(dlg.extraText, "")
            verify(!find(dlg, "confirm_extra"))
            mouseClick(find(dlg, "confirm_cancel"))
            tryVerify(() => dlg.shown < 0.05)
            let extra = 0
            const count = () => extra++
            dlg.extraConfirmed.connect(count)
            dlg.extraText = "Delete App"
            dlg.open = true
            tryVerify(() => dlg.shown > 0.95)
            const del = find(dlg, "confirm_extra")
            verify(del)
            mouseClick(del)
            compare(extra, 1)
            verify(!dlg.open)
            verify(home.iconRect(photos).width > 0, "the extra choice is not the plain remove")
            dlg.extraConfirmed.disconnect(count)
            dlg.extraText = ""
        }

        function test_minusBadgeRemovesAfterConfirm() {
            enterEditMode()
            const d = home.delegateOf("app:" + settings)
            const m = find(d, "minusBadge")
            tryVerify(() => m.opacity > 0.95)
            const c = m.mapToItem(root, m.width / 2, m.height / 2)
            mouseClick(root, c.x, c.y)
            const dlg = find(home, "removeConfirm")
            verify(dlg.open)
            tryVerify(() => dlg.shown > 0.95)
            const cancel = find(dlg, "confirm_cancel")
            const k = cancel.mapToItem(root, cancel.width / 2, cancel.height / 2)
            mouseClick(root, k.x, k.y)
            verify(home.iconRect(settings).width > 0, "cancel keeps the app")
            // again, and confirm
            mouseClick(root, c.x, c.y)
            tryVerify(() => dlg.shown > 0.95)
            const ok = find(dlg, "confirm_confirm").mapToItem(root, 20, 20)
            mouseClick(root, ok.x, ok.y)
            tryVerify(() => home.iconRect(settings).width === 0)
        }

        function test_editModeIconsWiggleWithinLimits() {
            enterEditMode()
            const d = home.delegateOf("app:" + photos)
            const box = find(d, "homeIcon").parent
            let lo = 0, hi = 0
            for (let i = 0; i < 40; ++i) {
                lo = Math.min(lo, box.rotation)
                hi = Math.max(hi, box.rotation)
                wait(10)
            }
            verify(hi > 0.5 && lo < -0.5, "wiggles both ways: " + lo + " .. " + hi)
            verify(hi <= 1.81 && lo >= -1.81, "within +-1.8 deg: " + lo + " .. " + hi)
            ShellState.editMode = false
            tryVerify(() => Math.abs(box.rotation) < 0.05)
        }

        function test_editModeTapDoesNotLaunch() {
            enterEditMode()
            tapIcon(photos)
            compare(launchSpy.count, 0)
        }

        function test_dragReordersLive() {
            enterEditMode()
            const first = pageItems(0)[0]
            compare(first, "app:" + photos)
            const a = center(photos)
            // drag to the empty cell after the last icon (row 4, column 3)
            const tx = home.gridX0 + 3.5 * home.cellW, ty = home.gridY0 + 4 * home.rowH + 31
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 12; ++i) { mouseMove(root, a.x + (tx - a.x) * i / 12, a.y + (ty - a.y) * i / 12); wait(10) }
            compare(home.dragKey, "app:" + photos)
            wait(250)
            // neighbours already sprang aside while the finger is still down
            tryVerify(() => home.iconRect(settings).x < a.x - 1 && home.iconRect(settings).y < a.y + 1, 2000)
            const s = home.delegateOf("app:" + settings)
            tryVerify(() => Math.abs(s.sceneX() - (home.gridX0)) < 2 && Math.abs(s.y - home.gridY0) < 2, 2000)
            mouseRelease(root, tx, ty)
            compare(home.dragKey, "")
            const ids = pageItems(0)
            compare(ids[0], "app:" + settings)
            compare(ids[ids.length - 1], "app:" + photos)
        }

        function test_dragToScreenEdgeFlipsPage() {
            twoPages()
            home.goToPage(0)
            settle()
            enterEditMode()
            const key = pageItems(0)[pageItems(0).length - 1]
            home.layoutModel.layout = L.move(home.layoutModel.layout, key, 0, 0)   // top of page 1 is a widget: take an icon below
            tryVerify(itemsSettled, 3000)
            const c = center(home.layoutModel.layout.pages[0].find(i => i.type === "app").appId)
            mousePress(root, c.x, c.y)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, c.x + (385 - c.x) * i / 6, c.y); wait(10) }
            tryVerify(() => Math.round(home.pagePosition) === 1, 3000)
            const id = home.dragKey
            mouseRelease(root, 385, c.y)
            settle()
            compare(ShellState.homePage, 1)
            verify(home.layoutModel.pageOf(id) === 1, "dropped on page 2: " + home.layoutModel.pageOf(id))
        }

        function test_dropOnIconCreatesFolder() {
            enterEditMode()
            const a = center(photos), b = center(settings)
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, a.x + (b.x - a.x) * i / 8, a.y + (b.y - a.y) * i / 8); wait(10) }
            wait(650)                                   // dwell
            compare(home.mergeTarget, "app:" + settings)
            mouseRelease(root, b.x, b.y)
            const first = home.layoutModel.layout.pages[0][0]
            compare(first.type, "folder")
            compare(first.apps, [settings, photos])
            verify(first.name.length > 0)
            verify(pageItems(0).indexOf("app:" + photos) < 0)
            // both apps now report the folder icon as their rect
            verify(home.iconRect(photos).width > 0)
        }

        function test_noFolderWithoutDwell() {
            enterEditMode()
            const a = center(photos), b = center(settings)
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, a.x + (b.x - a.x) * i / 8, a.y + (b.y - a.y) * i / 8); wait(5) }
            mouseRelease(root, b.x, b.y)
            verify(home.layoutModel.layout.pages[0].every(i => i.type !== "folder"))
        }

        function makeFolder() {
            home.layoutModel.createFolder("app:" + settings, "app:" + photos)
            wait(50)
        }

        function test_folderOpensZoomsAndLaunches() {
            makeFolder()
            const folderKey = home.layoutModel.layout.pages[0][0].id
            const d = home.delegateOf(folderKey)
            const c = d.iconBox.mapToItem(root, d.iconBox.width / 2, d.iconBox.height / 2)
            mouseClick(root, c.x, c.y)
            compare(ShellState.folderOpen, true)
            const fv = find(home, "folderView")
            verify(fv.open)
            tryVerify(() => fv.shown > 0.97, 3000)
            // blurred/dimmed backdrop is driven by the same spring
            verify(find(home, "homeStage").focusProgress > 0.9)
            const r = home.iconRect(photos)
            verify(r.width > 0)
            const pr = fv.panelRect
            verify(r.x >= pr.x && r.x + r.width <= pr.x + pr.width && r.y >= pr.y && r.y + r.height <= pr.y + pr.height)
            mouseClick(root, r.x + r.width / 2, r.y + r.height / 2)
            compare(launchSpy.count, 1)
            compare(ShellState.launchingAppId, photos)
            compare(ShellState.launchOrigin, r)
            compare(ShellState.folderOpen, false)
        }

        function test_folderClosesOnTapOutsideAndIsInterruptible() {
            makeFolder()
            const d = home.delegateOf(home.layoutModel.layout.pages[0][0].id)
            const c = d.iconBox.mapToItem(root, d.iconBox.width / 2, d.iconBox.height / 2)
            mouseClick(root, c.x, c.y)
            const fv = find(home, "folderView")
            wait(120)                                   // mid-zoom
            const mid = fv.shown
            verify(mid > 0 && mid < 0.99, "mid " + mid)
            mouseClick(root, 30, 760)                   // close while opening
            compare(ShellState.folderOpen, false)
            tryVerify(() => fv.shown < 0.01, 3000)
            verify(!fv.visible)
        }

        function test_folderRenameAndPersist() {
            makeFolder()
            const key = home.layoutModel.layout.pages[0][0].id
            home.layoutModel.renameFolder(key, "Work")
            compare(home.layoutModel.item(key).name, "Work")
            home.openFolder(key)
            tryVerify(() => find(home, "folderView").shown > 0.95, 3000)
            compare(find(home, "homeFolderTitle").text, "Work")
            home.closeFolder()
        }

        function test_dragAppOutOfFolder() {
            makeFolder()
            const key = home.layoutModel.layout.pages[0][0].id
            home.layoutModel.addToFolder(key, "app:" + clock)         // a third app, so the folder survives
            enterEditMode()
            home.openFolder(key)
            const fv = find(home, "folderView")
            tryVerify(() => fv.shown > 0.97, 3000)
            const r = home.iconRect(clock)
            mousePress(root, r.x + 30, r.y + 30)
            for (let i = 1; i <= 14; ++i) { mouseMove(root, r.x + 30, r.y + 30 + i * 30); wait(12) }
            compare(home.dragKey, "app:" + clock)
            verify(!ShellState.folderOpen, "folder closed once the icon left the panel")
            wait(150)
            mouseRelease(root, r.x + 30, r.y + 450)
            compare(home.dragKey, "")
            tryVerify(() => home.layoutModel.find("app:" + clock).where === "page")
            compare(home.layoutModel.item(key).apps.length, 2)
        }


        function test_dragOutOfFolderFollowsFinger() {
            makeFolder()
            const key = home.layoutModel.layout.pages[0][0].id
            home.layoutModel.addToFolder(key, "app:" + clock)
            enterEditMode()
            home.openFolder(key)
            const fv = find(home, "folderView")
            tryVerify(() => fv.shown > 0.97, 3000)
            const r = home.iconRect(clock)
            mousePress(root, r.x + 30, r.y + 30)
            for (let i = 1; i <= 14; ++i) { mouseMove(root, r.x + 30, r.y + 30 + i * 30); wait(12) }
            compare(home.dragKey, "app:" + clock)
            tryVerify(() => fv.shown < 0.02, 3000)          // the panel is gone, the finger is still down
            const pts = [[200, 560], [215, 590], [260, 640], [300, 690]]
            for (const p of pts) {
                mouseMove(root, p[0], p[1])
                wait(30)
                fuzzyCompare(home.dragOrigin.x, p[0] - home.cellW / 2, 1.5)
                fuzzyCompare(home.dragOrigin.y, p[1] - home.iconSize / 2, 1.5)
                const d = home.delegateOf("app:" + clock)
                fuzzyCompare(d.sceneX(), home.dragOrigin.x, 1.5)
            }
            // release over the empty area below the last icon: it lands at the end of the page
            const tx = home.gridX0 + 3.5 * home.cellW, ty = home.gridY0 + 4 * home.rowH + 31
            mouseMove(root, tx, ty)
            wait(250)
            mouseRelease(root, tx, ty)
            compare(home.dragKey, "")
            const page = home.layoutModel.layout.pages[0]
            compare(page[page.length - 1].id, "app:" + clock)
            compare(home.layoutModel.item(key).apps.length, 2)
        }

        function test_dragOutOfFolderHoldsAtEdgeFlipsPage() {
            makeFolder()
            const key = home.layoutModel.layout.pages[0][0].id
            home.layoutModel.addToFolder(key, "app:" + clock)
            enterEditMode()
            home.openFolder(key)
            const fv = find(home, "folderView")
            tryVerify(() => fv.shown > 0.97, 3000)
            const r = home.iconRect(clock)
            mousePress(root, r.x + 30, r.y + 30)
            for (let i = 1; i <= 14; ++i) { mouseMove(root, r.x + 30, r.y + 30 + i * 30); wait(12) }
            tryVerify(() => fv.shown < 0.02, 3000)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, 200 + (388 - 200) * i / 6, 520); wait(15) }
            tryVerify(() => Math.round(home.pagePosition) === 1, 3000)
            mouseRelease(root, 388, 520)
            settle()
            compare(home.layoutModel.pageOf("app:" + clock), 1)
        }

        function test_minusBadgeOfCornerIconsRemovesNotPicker() {
            enterEditMode()
            const first = pageItems(0)[0]
            const lastOfRow = pageItems(0)[3]
            for (const key of [first, lastOfRow]) {
                const m = find(home.delegateOf(key), "minusBadge")
                tryVerify(() => m.opacity > 0.95)
                const c = m.mapToItem(root, m.width / 2, m.height / 2)
                mouseClick(root, c.x, c.y)
                const dlg = find(home, "removeConfirm")
                verify(dlg.open, "confirm opens for " + key)
                compare(home.pickerOpen, false)
                compare(home.removeKey, key)
                dlg.canceled()
                dlg.open = false
                wait(50)
            }
        }

        function test_tapOnEmptyWallpaperLeavesEditMode() {
            enterEditMode()
            mouseClick(root, home.gridX0 + 3.5 * home.cellW, home.gridY0 + 5.5 * home.rowH)
            compare(ShellState.editMode, false)
        }

        function test_removedAppCanBeAddedBack() {
            home.layoutModel.remove("app:" + settings)
            wait(50)
            verify(home.layoutModel.hidden().indexOf(settings) >= 0)
            compare(home.layoutModel.find("app:" + settings), null)
            verify(home.addApp(settings))
            verify(home.layoutModel.find("app:" + settings) !== null)
            compare(home.layoutModel.hidden().indexOf(settings), -1)
            verify(!home.addApp("org.example.not-installed"))
        }

        function test_iconRectEmptyWhileLibraryShows() {
            verify(home.iconRect(phone).width > 0)
            ShellState.appLibraryOpen = true
            settle()
            compare(home.iconRect(phone).width, 0)
            compare(home.iconRect(photos).width, 0)
        }

        function test_dockFadesTowardsTodayAndPullDownIsIgnoredThere() {
            home.goToPage(-1)
            settle()
            compare(home.dockOpacity, 0)
            compare(find(home, "pageDots").opacity, 0)
            drag(200, 300, 200, 560, 8)
            compare(ShellState.searchOpen, false)
            compare(ShellState.searchProgress, 0)
        }

        function test_singlePageHasOneDot() {
            compare(home.layoutModel.pageCount, 1)
            compare(find(home, "pageDots").count, 1)
        }

        function test_offscreenPagesAreCulledAndPagedAsOneLayer() {
            twoPages()
            const d = home.delegateOf(home.layoutModel.layout.pages[1][0].id)
            verify(!d.visible, "page 2 is culled while page 1 shows")
            verify(home.delegateOf("app:" + phone).visible)           // the dock never is
            home.goToPage(1)
            tryVerify(() => d.visible, 1000)
            settle()
            fuzzyCompare(find(home, "pageLayer").x, -home.width, 0.5)
            verify(!home.delegateOf(home.layoutModel.layout.pages[0][1].id).visible)
        }

        // Paging only moves the page layer: once every page was shown, swiping creates, reloads and
        // re-blurs nothing. (On the phone each frame of a swipe re-captured and re-blurred every
        // widget and folder tile, which made paging lag.) Each wallpaper Material cuts its rect out
        // of one blur shared by all Materials of its kind; swiping must not add or drop any.
        function walkItems(item, out) {
            out.push(item)
            for (let i = 0; i < item.children.length; ++i)
                walkItems(item.children[i], out)
            return out
        }
        function test_pagingRebuildsNothing() {
            Backdrops.wallpaper = wallStandIn
            try {
                pagingRebuildsNothing()
            } finally {
                Backdrops.wallpaper = null
            }
        }
        function pagingRebuildsNothing() {
            const m = home.layoutModel
            m.createFolder("app:" + settings, "app:" + photos)
            m.addWidget("weather", "medium", 0)
            m.addWidget("clock", "small", 0)
            m.addWidget("stack", "medium", 1)
            tryVerify(itemsSettled, 3000)
            settle()
            const pages = m.pageCount
            verify(pages >= 2)
            const swipe = (forward) => {
                if (forward) drag(330, 420, 60, 420, 8)
                else drag(60, 420, 330, 420, 8)
                settle()
            }
            const roundTrip = () => {
                for (let i = 0; i < pages - 1; ++i) swipe(true)
                compare(home.pagePosition, pages - 1)
                for (let i = 0; i < pages - 1; ++i) swipe(false)
                compare(home.pagePosition, 0)
            }
            roundTrip()                                   // first visit of every page

            const delegates = home.slotList.map(s => home.delegateOf(s.key))
            const widgets = delegates.map(d => d.widgetItem)
            verify(widgets.filter(w => w !== null).length >= 3)
            const all = walkItems(home, [])
            const images = all.filter(it => String(it).indexOf("QQuickImage") === 0)
            verify(images.length >= 20, "icons found: " + images.length)
            const materials = all.filter(it => it.spec !== undefined && it.shared === true && it.kind !== undefined)
            verify(materials.length >= 4, "wallpaper materials: " + materials.length)
            let imageEvents = 0
            const onImage = () => ++imageEvents
            for (const img of images) { img.statusChanged.connect(onImage); img.sourceChanged.connect(onImage) }
            const blurs = Backdrops.sharedBlurCount

            roundTrip()
            roundTrip()

            for (const img of images) { img.statusChanged.disconnect(onImage); img.sourceChanged.disconnect(onImage) }
            compare(imageEvents, 0, "no icon is requested again while paging")
            const after = home.slotList.map(s => home.delegateOf(s.key))
            compare(after.length, delegates.length)
            for (let i = 0; i < after.length; ++i) {
                verify(after[i] === delegates[i], "delegate kept: " + home.slotList[i].key)
                verify(after[i].widgetItem === widgets[i], "widget kept: " + home.slotList[i].key)
            }
            compare(Backdrops.sharedBlurCount, blurs)
            // GL: every wallpaper Material samples a shared blur (none blurs on its own).
            for (const mat of materials)
                if (mat.effectsAvailable) verify(mat._sharedBlur !== null, "shared blur for " + mat.kind)
        }

        function todayHosts() {
            const hosts = []
            const walk = (it) => { if (it.objectName === "todayWidget") hosts.push(it); for (const k of it.children) walk(k) }
            walk(find(home, "todayPage"))
            return hosts
        }
        function test_todayPageSharesGridEdges() {
            const hosts = todayHosts()
            compare(hosts.length, 4)
            const r = hosts.map(h => h.mapToItem(find(home, "todayPage"), 0, 0, h.width, h.height))
            // the same frames and edges as the home grid: small 158 x 158, medium 338 wide, from x 27.5
            fuzzyCompare(r[0].width, 158, 0.5)
            fuzzyCompare(r[0].height, 158, 0.5)
            fuzzyCompare(r[0].x, 27.5, 0.5)
            fuzzyCompare(r[2].width, 338, 0.5)
            fuzzyCompare(r[1].x + r[1].width, r[2].x + r[2].width, 0.5)   // small widget edge == medium widget edge
            fuzzyCompare(r[0].x, r[2].x, 0.5)
            fuzzyCompare(r[0].x, home.width - (r[2].x + r[2].width), 0.6)  // symmetric margins
        }

        // ------------------------------------------------------------ widgets
        function test_widgetsOccupyGridSpans() {
            home.addWidget("clock", "small")
            home.addWidget("weather", "medium")
            wait(100)
            const slots = home.slotList.filter(s => s.item.type === "widget")
            compare(slots.length, 2)
            const sizes = slots.map(s => s.w + "x" + s.h).sort()
            compare(sizes, ["2x2", "4x2"])
            for (const s of slots) {
                const d = home.delegateOf(s.key)
                fuzzyCompare(d.width, s.w * home.cellW, 0.5)
                fuzzyCompare(d.height, s.h * home.rowH, 0.5)
                // the frame spans icon edge to icon edge plus a 4 pt overhang per side
                const f = find(d, "widgetHost")
                fuzzyCompare(f.width, (s.w - 1) * 90 + 68, 0.5)
                fuzzyCompare(f.height, (s.h - 1) * 98 + 60, 0.5)
            }
            const small = find(home.delegateOf(slots.find(s => s.w === 2).key), "widgetHost")
            fuzzyCompare(small.width, small.height, 0.5)
            // no overlap with icons
            const w = home.delegateOf(slots[0].key)
            const ic = home.iconRect(photos)
            verify(ic.width === 0 || ic.y >= w.y || ic.x >= w.sceneX() + w.width)
        }

        function test_widgetPickerPlacesWidget() {
            enterEditMode()
            const plus = find(home, "addWidgetButton").mapToItem(root, 20, 12)
            mouseClick(root, plus.x, plus.y)
            const picker = find(home, "widgetPicker")
            verify(picker.open)
            tryVerify(() => picker.progress > 0.97, 3000)
            const card = find(picker, "galleryAdd_clock")
            const c = card.mapToItem(root, 60, 20)
            mouseClick(root, c.x, c.y)
            compare(picker.open, false)
            const widgets = home.slotList.filter(s => s.item.type === "widget")
            compare(widgets.length, 1)
            compare(widgets[0].item.widget, "clock")
        }

        // Start-up cost: icons carry no widget host and no remove badge outside edit mode; the
        // jiggle of all items runs off one shared clock.
        function test_lazyHostsAndSharedJiggleClock() {
            home.addWidget("clock", "small")
            wait(50)
            const wkey = home.slotList.find(s => s.item.type === "widget").key
            const akey = home.slotList.find(s => s.item.type === "app").key
            verify(home.delegateOf(wkey).widgetHost !== null)
            verify(find(home.delegateOf(wkey), "widgetHost") !== null)
            compare(home.delegateOf(akey).widgetHost, null)
            compare(find(home.delegateOf(akey), "widgetHost"), null)
            compare(find(home.delegateOf(akey), "minusBadge"), null)
            compare(JiggleClock.users, 0)
            enterEditMode()
            verify(find(home.delegateOf(akey), "minusBadge") !== null)
            verify(JiggleClock.users > 0)
            const t0 = JiggleClock.t
            const r0 = home.delegateOf(akey).jigRotation
            tryVerify(() => JiggleClock.t > t0)
            tryVerify(() => home.delegateOf(akey).jigRotation !== r0)
            ShellState.editMode = false
            tryCompare(JiggleClock, "users", 0)
            tryVerify(() => find(home.delegateOf(akey), "minusBadge") === null, 3000)
        }

        function test_widgetRemovedByMinus() {
            home.addWidget("clock", "small")
            wait(50)
            enterEditMode()
            const key = home.slotList.find(s => s.item.type === "widget").key
            const m = find(home.delegateOf(key), "minusBadge")
            tryVerify(() => m.opacity > 0.95)
            const c = m.mapToItem(root, m.width / 2, m.height / 2)
            mouseClick(root, c.x, c.y)
            const dlg = find(home, "removeConfirm")
            verify(dlg.open)
            compare(dlg.title, "Remove widget?")
            tryVerify(() => dlg.shown > 0.95)
            const ok = find(dlg, "confirm_confirm")
            const o = ok.mapToItem(root, ok.width / 2, ok.height / 2)
            mouseClick(root, o.x, o.y)
            verify(home.slotList.every(s => s.item.type !== "widget"))
        }

        // B-1: every widget renders the type stored in the layout, whatever the delegate order
        function test_addedWidgetRendersItsType() {
            home.addWidget("weather", "small")
            home.addWidget("calendar", "medium")
            home.addWidget("battery", "small")
            wait(100)
            const want = { weather: "WeatherWidget", calendar: "CalendarWidget", battery: "BatteryWidget" }
            const slots = home.slotList.filter(s => s.item.type === "widget")
            compare(slots.length, 3)
            for (const s of slots) {
                const loader = find(home.delegateOf(s.key), "widgetLoader")
                verify(loader.item, "loaded " + s.item.widget)
                verify(String(loader.item).indexOf(want[s.item.widget]) === 0,
                       s.item.widget + " renders " + String(loader.item))
                compare(loader.item.size, s.item.size)
            }
        }

        // B-2: a tap on a widget opens its app, with the widget frame as the launch origin
        function test_tapWidgetLaunchesItsApp() {
            home.addWidget("weather", "small")
            let s = null
            tryVerify(() => (s = home.slotList.find(x => x.item.type === "widget")) && home.delegateOf(s.key))
            const f = find(home.delegateOf(s.key), "widgetHost")
            // Not a fixed wait: the displaced icons spring out of the widget's cells first.
            const r = settledRect(f)
            waitForHit(s.key, r.x + r.width / 2, r.y + r.height / 2)
            mouseClick(root, r.x + r.width / 2, r.y + r.height / 2)
            compare(ShellState.launchingAppId, "org.tessera.mock.weather")
            compare(launchSpy.count, 1)
            fuzzyCompare(ShellState.launchOrigin.width, 158, 0.5)
            fuzzyCompare(ShellState.launchOrigin.x, r.x, 0.5)
        }

        function test_verticalSwipeOnStackPagesStack() {
            home.addWidget("stack", "small")
            let s = null
            tryVerify(() => (s = home.slotList.find(x => x.item.type === "widget")) && home.delegateOf(s.key))
            const host = find(home.delegateOf(s.key), "widgetHost")
            tryVerify(() => host.stack, 3000, "the stack widget is loaded")
            const stack = host.stack
            compare(stack.currentIndex, 0)
            const r = settledRect(host)
            const x = r.x + r.width / 2
            waitForHit(s.key, x, r.y + r.height - 20)
            mousePress(root, x, r.y + r.height - 20)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, x, r.y + r.height - 20 - i * 12); wait(12) }
            verify(stack.position > 0.3, "the stack follows the finger: " + stack.position)
            compare(ShellState.searchProgress, 0)
            mouseRelease(root, x, r.y + r.height - 140)
            tryCompare(stack, "currentIndex", 1)
            compare(ShellState.searchOpen, false)
            compare(launchSpy.count, 0)
            tryVerify(() => Math.abs(stack.position - 1) < 0.01, 3000)
        }

        function test_verticalSwipeOnPlainWidgetOpensSearch() {
            home.addWidget("weather", "small")
            let s = null
            tryVerify(() => (s = home.slotList.find(x => x.item.type === "widget")) && home.delegateOf(s.key))
            const host = find(home.delegateOf(s.key), "widgetHost")
            const r = settledRect(host)
            const x = r.x + r.width / 2, y = r.y + 30
            waitForHit(s.key, x, y)
            mousePress(root, x, y)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, x, y + i * 14); wait(10) }
            tryVerify(() => ShellState.searchProgress > 0.2, 1000, "pull-down search from a widget: " + ShellState.searchProgress)
            mouseRelease(root, x, y + 112)
            compare(ShellState.searchProgress, 0)
            ShellState.searchOpen = false
        }

        // ------------------------------------------------------------ edit mode by holding (HS-3)
        function test_longPressEmptySpaceEntersEditMode() {
            compare(home.hit(Qt.point(300, 640)), "")
            mousePress(root, 300, 640)
            wait(650)
            compare(ShellState.editMode, true)
            compare(Haptics.lastEvent, "impact-light")
            compare(find(home, "contextMenu").open, false)
            mouseRelease(root, 300, 640)
            compare(ShellState.editMode, true)
        }

        function test_holdAfterMenuEntersEditMode() {
            const c = longPress(photos)
            verify(find(home, "contextMenu").open)
            compare(ShellState.editMode, false)
            wait(1150)                                           // 1.0 s more without moving
            compare(ShellState.editMode, true)
            compare(find(home, "contextMenu").open, false)
            compare(home.dragKey, "app:" + photos)               // picked up under the finger
            mouseRelease(root, c.x, c.y)
            compare(home.dragKey, "")
            compare(pageItems(0)[0], "app:" + photos)            // dropped where it was
            compare(ShellState.editMode, true)
        }

        function test_longPressOnTodayOrLibraryDoesNotEnterEditMode() {
            home.goToPage(-1)
            settle()
            mousePress(root, 200, 780)
            wait(700)
            mouseRelease(root, 200, 780)
            compare(ShellState.editMode, false)
            ShellState.appLibraryOpen = true
            settle()
            mousePress(root, 200, 820)
            wait(700)
            mouseRelease(root, 200, 820)
            compare(ShellState.editMode, false)
        }

        // ------------------------------------------------------------ peek and menu (HS-7)
        function test_peekBlurGrowsBeforeCommit() {
            // The peek grows with the time held, from 0.15 s to the commit at 0.5 s: a host that
            // renders slower than one frame in those 350 ms (QEMU) has no frame to show it in.
            if (Session.timeoutScale > 1)
                skip("needs a frame inside the 350 ms peek window (TESSERA_TEST_TIMEOUT_SCALE > 1)")
            const c = center(photos)
            const stage = find(home, "homeStage")
            const menu = find(home, "contextMenu")
            // Every frame of the hold counts (one sample after a fixed wait misses it on a slow
            // host): the peek and the blur must grow while the menu is still closed.
            let peeked = 0
            const watch = () => {
                if (home.peekProgress > 0 && stage.blurRadius > 0 && !menu.open && home.liftKey === "app:" + photos)
                    peeked++
            }
            home.peekProgressChanged.connect(watch)
            stage.blurRadiusChanged.connect(watch)
            mousePress(root, c.x, c.y)
            tryVerify(() => menu.open, 3000 * Session.timeoutScale)
            home.peekProgressChanged.disconnect(watch)
            stage.blurRadiusChanged.disconnect(watch)
            verify(peeked > 0, "no peek with blur before the menu opened")
            mouseRelease(root, c.x, c.y)
            tryVerify(() => stage.blurRadius > 20)
        }

        function test_widgetStaysSharpWhenLifted() {
            home.addWidget("calendar", "medium")
            wait(100)
            const s = home.slotList.find(x => x.item.type === "widget")
            const d = home.delegateOf(s.key)
            const f = find(d, "widgetHost")
            const r = f.mapToItem(root, 0, 0, f.width, f.height)
            mousePress(root, r.x + r.width / 2, r.y + r.height / 2)
            wait(650)
            mouseRelease(root, r.x + r.width / 2, r.y + r.height / 2)
            const menu = find(home, "contextMenu")
            verify(menu.open)
            tryVerify(() => menu.shown > 0.95)
            const stage = find(home, "homeStage")
            verify(stage.blurRadius > 20)
            // the lifted widget is drawn in the lift layer, outside the blurred stage
            verify(d.lifted)
            compare(d.parent, find(home, "liftLayer"))
            let p = d.parent, inStage = false
            while (p) { if (p === stage) inStage = true; p = p.parent }
            verify(!inStage)
            // widget rows: sizes, edit, remove
            verify(find(menu, "menuSize_small") !== null)
            verify(find(menu, "menuSize_large") !== null)
            verify(find(menu, "menuAction_remove") !== null)
            mouseClick(root, 200, 800)                            // dismiss
            compare(menu.open, false)
            tryVerify(() => !d.lifted, 2000)
        }

        function openMenuOn(key) {
            const d = home.delegateOf(key)
            const r = d.iconBox.mapToItem(root, 0, 0, d.iconBox.width, d.iconBox.height)
            mousePress(root, r.x + r.width / 2, r.y + r.height / 2)
            wait(650)
            mouseRelease(root, r.x + r.width / 2, r.y + r.height / 2)
            const menu = find(home, "contextMenu")
            verify(menu.open)
            tryVerify(() => menu.shown > 0.95)
            return r
        }

        function test_menuAboveForLowerHalfAndReversed() {
            const menu = find(home, "contextMenu")
            // an icon in the upper half: menu below, nearest row (Edit Home Screen) first
            let r = openMenuOn("app:" + photos)
            verify(menu.below)
            let edit = find(menu, "menuAction_edit").mapToItem(root, 0, 0)
            let rm = find(menu, "menuAction_remove").mapToItem(root, 0, 0)
            verify(edit.y < rm.y)
            fuzzyCompare(menu.menuY, r.y + r.height + 10, 0.5)
            mouseClick(root, 200, 800)
            tryVerify(() => menu.shown < 0.01)
            // an icon in row 5 (lower half): menu above, the rows read bottom-up
            const low = pageItems(0)[16]
            r = openMenuOn(low)
            verify(r.y + r.height / 2 > home.height / 2)
            verify(!menu.below)
            edit = find(menu, "menuAction_edit").mapToItem(root, 0, 0)
            rm = find(menu, "menuAction_remove").mapToItem(root, 0, 0)
            verify(edit.y > rm.y, "Edit Home Screen sits next to the item")
            fuzzyCompare(menu.menuY + menu.menuHeight, r.y - 10, 0.5)
            mouseClick(root, 200, 40)
        }

        function test_menuAnchorsRightForRightColumns() {
            const menu = find(home, "contextMenu")
            let r = openMenuOn(pageItems(0)[3])                   // column 3
            compare(menu.anchor, "right")
            fuzzyCompare(menu.menuX + menu.menuWidth, Math.min(r.x + r.width, home.width - 16), 0.5)
            mouseClick(root, 200, 800)
            tryVerify(() => menu.shown < 0.01)
            r = openMenuOn(pageItems(0)[1])                        // column 1
            compare(menu.anchor, "left")
            fuzzyCompare(menu.menuX, Math.max(r.x, 16), 0.5)
            mouseClick(root, 200, 800)
        }

        function test_slideAcrossRowsSelectsOnLift() {
            const menu = find(home, "contextMenu")
            openMenuOn("app:" + photos)
            const edit = find(menu, "menuAction_edit"), rm = find(menu, "menuAction_remove")
            const a = edit.mapToItem(root, edit.width / 2, edit.height / 2)
            const b = rm.mapToItem(root, rm.width / 2, rm.height / 2)
            const before = Haptics.eventCount
            mousePress(root, a.x, a.y)
            compare(menu.hoverIndex, 0)
            for (let i = 1; i <= 6; ++i) { mouseMove(root, a.x, a.y + (b.y - a.y) * i / 6); wait(10) }
            compare(menu.hoverIndex, 1)
            verify(Haptics.eventCount > before)
            compare(Haptics.lastEvent, "selection")
            mouseRelease(root, b.x, b.y)
            compare(menu.open, false)
            verify(find(home, "removeConfirm").open, "the row under the finger fired on lift")
            compare(ShellState.editMode, false)
        }

        // ------------------------------------------------------------ fixed folder panel (HS-5, HS-11)
        function openFolderOf(n) {
            makeFolder()
            const key = home.layoutModel.layout.pages[0][0].id
            const rest = pageItems(0).filter(k => k.indexOf("app:") === 0)
            for (let i = 0; i < n - 2; ++i) home.layoutModel.addToFolder(key, rest[i])
            home.openFolder(key)
            const fv = find(home, "folderView")
            tryVerify(() => fv.shown > 0.97, 3000)
            return fv
        }

        // The folder's white app labels need a panel that is not near-white: with blur the panel is
        // the blurred home under the spec's veil (white 30 % / black 35 %), without blur (software,
        // Reduce Transparency) a dark stand-in. It used to stack the veil on the "regular" kind's
        // 62 % near-white tint.
        function test_folderPanelKeepsLabelsLegible() {
            const fv = openFolderOf(3)
            const m = find(fv, "folderPanelMaterial")
            verify(m, "panel material")
            verify(m.spec.darkStyle, "dark stand-ins without blur")
            verify(m.spec.solid.hslLightness < 0.2, "solid " + m.spec.solid)
            if (m.effectsAvailable && m.tint !== undefined) {
                verify(m.tintColor.a <= 0.35 + 1e-6, "veil alpha " + m.tintColor.a)
            }
        }

        function test_folderPanelSizeIndependentOfCount() {
            let fv = openFolderOf(2)
            const a = fv.panelRect
            compare(a.width, 312)
            compare(a.height, 312)
            fuzzyCompare(a.x, (home.width - 312) / 2, 0.5)
            home.closeFolder()
            tryVerify(() => fv.shown < 0.01, 3000)
            home.layoutModel.load()
            wait(50)
            fv = openFolderOf(9)
            compare(fv.panelRect, a)
            compare(fv.pageCount, 1)
        }

        function test_folderPagesAfterNineApps() {
            const fv = openFolderOf(11)
            compare(fv.pageCount, 2)
            verify(find(fv, "folderDots").visible)
            compare(fv.currentPage, 0)
            // the tenth app is on the second page: its rect is not in the panel until the panel pages
            const tenth = home.layoutModel.item(fv.folderId).apps[9]
            const pr = fv.panelRect, t0 = home.iconRect(tenth)
            verify(t0.width === 0 || t0.y + t0.height <= pr.y || t0.y >= pr.y + pr.height || t0.x >= pr.x + pr.width || t0.x + t0.width <= pr.x,
                   "not in the panel: " + t0)
            fv.goToPage(1)
            tryVerify(() => Math.abs(fv.pagePosition - 1) < 0.01, 3000)
            verify(home.iconRect(tenth).width > 0)
        }

        function test_folderPanelSwipePages() {
            const fv = openFolderOf(11)
            const pr = fv.panelRect
            const y = pr.y + pr.height / 2
            drag(pr.x + pr.width - 30, y, pr.x + 40, y, 8)
            tryVerify(() => fv.currentPage === 1 && Math.abs(fv.pagePosition - 1) < 0.01, 3000)
            compare(launchSpy.count, 0)
            drag(pr.x + 40, y, pr.x + pr.width - 30, y, 8)
            tryVerify(() => fv.currentPage === 0, 3000)
        }

        // A short thumb flick pages a folder both ways, also when the fingertip rolls back 2-3 pt
        // as it lifts (against the flick); a slow short drag does not.
        function test_folderFlickPagesBothWaysWithRollBack() {
            const fv = openFolderOf(11)
            const pr = fv.panelRect
            const y = pr.y + pr.height / 2
            const cx = pr.x + pr.width / 2
            function flick(d, back) {
                mousePress(root, cx, y)
                for (let i = 1; i <= 5; ++i) { mouseMove(root, cx + d * i / 5, y); wait(12) }
                const end = cx + d - Math.sign(d) * back
                mouseMove(root, end, y + 1)
                wait(8)
                mouseRelease(root, end, y + 1)
            }
            for (const back of [0, 2, 3]) {
                flick(-60, back)
                tryVerify(() => fv.currentPage === 1 && Math.abs(fv.pagePosition - 1) < 0.01, 3000, "forward, roll-back " + back)
                flick(60, back)
                tryVerify(() => fv.currentPage === 0 && Math.abs(fv.pagePosition) < 0.01, 3000, "back, roll-back " + back)
            }
            compare(launchSpy.count, 0)
            drag(cx, y, cx - 40, y, 6, true, 60)
            wait(150)
            tryVerify(() => Math.abs(fv.pagePosition) < 0.01, 3000)
            compare(fv.currentPage, 0)
            // the rule itself is mirror-symmetric
            for (const v of [0.3, 0.7, 1.5])
                for (const at of [0.05, 0.3, 0.55])
                    compare(fv.releaseTarget(1, 1 + at, v) - 1, -(fv.releaseTarget(1, 1 - at, -v) - 1), "at " + at + " v " + v)
        }

        function test_dragToPanelEdgeFlipsFolderPage() {
            const fv = openFolderOf(11)
            enterEditMode()
            const first = home.layoutModel.item(fv.folderId).apps[0]
            const r = home.iconRect(first)
            const pr = fv.panelRect
            mousePress(root, r.x + 30, r.y + 30)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, r.x + 30 + (pr.x + pr.width - 8 - r.x - 30) * i / 8, r.y + 30); wait(12) }
            compare(fv.dragApp, first)
            tryVerify(() => fv.currentPage === 1, 2500)
            mouseRelease(root, pr.x + pr.width - 8, r.y + 30)
            verify(ShellState.folderOpen, "dropping inside the panel keeps the folder open")
        }

        // ------------------------------------------------------------ launch, close, unlock (HS-8)
        function test_launchZoomsHomeAboutIcon() {
            const c = center(photos)
            mouseClick(root, c.x, c.y)
            verify(ShellState.appVisible)
            const content = find(home, "homeContent")
            tryVerify(() => home.launchZoom > 0.5, 2000)
            verify(content.zoomScale > 1.05, "scale " + content.zoomScale)
            fuzzyCompare(home.zoomCenter.x, c.x, 1)
            fuzzyCompare(home.zoomCenter.y, c.y, 1)
            compare(home.launchHiddenApp, photos)
            tryVerify(() => content.opacity < 0.01, 2000)
        }

        function test_closeReturnsHomeLayer() {
            tapIcon(photos)
            const content = find(home, "homeContent")
            tryVerify(() => home.launchZoom > 0.95, 2000)
            // An app that was open for a moment: the zoom settled and the faded-out home content
            // is no longer drawn (visible false); the close still finds the icon (seen under QEMU,
            // where the close came only after that point and zoomed about the screen centre).
            tryVerify(() => !content.visible, 3000 * Session.timeoutScale)
            const open = home.iconRect(photos)
            verify(open.width > 0, "icon rect while the app covers the home screen")
            AppWindowModel.closeAll()
            tryVerify(() => !ShellState.appVisible, 2000)
            const r = home.iconRect(photos)
            fuzzyCompare(home.zoomCenter.x, r.x + r.width / 2, 1)
            tryVerify(() => home.launchZoom < 0.01, 3000)
            tryVerify(() => content.opacity > 0.99 && Math.abs(content.zoomScale - 1) < 0.002, 2000)
            compare(home.launchHiddenApp, "")
        }

        function test_unlockFlyIn() {
            const content = find(home, "homeContent")
            ShellState.locked = true
            ShellState.lockProgress = 0
            fuzzyCompare(content.unlockScale, 1.25, 0.001)
            compare(content.opacity, 0)
            ShellState.lockProgress = 0.5
            fuzzyCompare(content.unlockScale, 1.125, 0.001)
            ShellState.lockProgress = 1
            ShellState.locked = false
            tryVerify(() => Math.abs(content.unlockScale - 1) < 0.001 && content.opacity > 0.999, 3000)
        }

        function test_reduceMotionUsesFade() {
            ShellState.reduceMotion = true
            const content = find(home, "homeContent")
            const fade = findChild(home, "reducedFadeAnim")
            verify(fade)
            let zoomed = false
            const watch = () => { if (content.zoomScale !== 1) zoomed = true }
            content.zoomScaleChanged.connect(watch)
            tapIcon(photos)
            verify(ShellState.appVisible)
            // A cross-fade, not a cut, checked right after the tap and not by sampling frames: a
            // slow host (QEMU) may render no frame inside the 200 ms.
            verify(fade.running, "no cross-fade")
            verify(content.opacity > 0.95, "the home screen cut to the app: " + content.opacity)
            compare(content.zoomScale, 1)
            tryVerify(() => content.opacity < 0.01, 1000 * Session.timeoutScale)
            content.zoomScaleChanged.disconnect(watch)
            verify(!zoomed, "the home screen zoomed under reduce motion")
            compare(content.zoomScale, 1)
            AppWindowModel.closeAll()
            tryVerify(() => content.opacity > 0.99, 1000)
            ShellState.reduceMotion = false
        }

        // ------------------------------------------------------------ drag and drop polish (HS-9)
        function test_pickUpScalesAndHidesLabel() {
            enterEditMode()
            const a = center(photos)
            const d = home.delegateOf("app:" + photos)
            const label = find(d, "homeLabel")
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 4; ++i) { mouseMove(root, a.x + i * 8, a.y + i * 6); wait(12) }
            compare(home.dragKey, "app:" + photos)
            compare(Haptics.lastEvent, "impact-light")
            tryVerify(() => Math.abs(d.scale - 1.15) < 0.01, 2000)
            tryVerify(() => label.opacity < 0.01, 1000)
            mouseRelease(root, a.x + 32, a.y + 24)
            tryVerify(() => Math.abs(d.scale - 1) < 0.01 && label.opacity > 0.99, 2000)
        }

        function test_mergePlatterShowsAfterDwell() {
            enterEditMode()
            const a = center(photos), b = center(settings)
            const target = home.delegateOf("app:" + settings)
            const platter = find(target, "mergePlatter")
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, a.x + (b.x - a.x) * i / 8, a.y + (b.y - a.y) * i / 8); wait(10) }
            compare(platter.visible, false)
            wait(600)
            compare(home.mergeTarget, "app:" + settings)
            tryVerify(() => platter.opacity > 0.9 && platter.scale > 1.15, 1000)
            mouseRelease(root, b.x, b.y)
            compare(Haptics.lastEvent, "notification-success")
            compare(home.layoutModel.layout.pages[0][0].type, "folder")
        }

        function test_fullDockRejectsDrop() {
            enterEditMode()
            const before = home.layoutModel.layout.dock.map(i => i.id)
            compare(before.length, 4)
            const a = center(photos)
            const tx = home.width / 2 - 45, ty = home.dockIconY + 30
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 12; ++i) { mouseMove(root, a.x + (tx - a.x) * i / 12, a.y + (ty - a.y) * i / 12); wait(10) }
            wait(300)
            compare(home.viewLayout.dock.map(i => i.id), before)     // nothing shifts in a full dock
            mouseRelease(root, tx, ty)
            compare(home.layoutModel.layout.dock.map(i => i.id), before)
            compare(home.layoutModel.find("app:" + photos).where, "page")
        }

        function test_emptyPageRemovedOnDone() {
            // page 2 holds one app; dragging it back to page 1 leaves page 2 empty
            const last = pageItems(0)[pageItems(0).length - 1]
            home.layoutModel.commit(L.move(home.layoutModel.layout, last, 1, 0))
            wait(50)
            compare(home.layoutModel.pageCount, 2)
            enterEditMode()
            home.goToPage(1)
            settle()
            const app = home.layoutModel.layout.pages[1][0].appId
            const c = center(app)
            mousePress(root, c.x, c.y)
            for (let i = 1; i <= 8; ++i) { mouseMove(root, c.x + (6 - c.x) * i / 8, c.y + 200 * i / 8); wait(12) }
            tryVerify(() => Math.round(home.pagePosition) === 0, 3000)
            mouseMove(root, 200, c.y + 200)
            wait(250)
            mouseRelease(root, 200, c.y + 200)
            compare(home.layoutModel.pageOf("app:" + app), 0)
            ShellState.editMode = false
            wait(50)
            compare(home.layoutModel.pageCount, 1)
        }

        function test_lockDuringDragRestoresItem() {
            enterEditMode()
            const before = JSON.stringify(home.layoutModel.layout)
            const a = center(photos)
            mousePress(root, a.x, a.y)
            for (let i = 1; i <= 10; ++i) { mouseMove(root, a.x + i * 20, a.y + i * 25); wait(12) }
            wait(250)
            compare(home.dragKey, "app:" + photos)
            ShellState.locked = true
            compare(home.dragKey, "")
            compare(ShellState.editMode, false)
            mouseRelease(root, a.x + 200, a.y + 250)
            compare(JSON.stringify(home.layoutModel.layout), before)
            ShellState.locked = false
        }

        // ------------------------------------------------------------ Today page (HS-12)
        function tapItem(it) {
            const c = it.mapToItem(root, it.width / 2, it.height / 2)
            mouseClick(root, c.x, c.y)
        }
        function test_todaySearchFieldOpensSearch() {
            home.goToPage(-1)
            settle()
            tapItem(find(home, "todaySearch"))
            compare(ShellState.searchOpen, true)
        }

        function test_todayScrollsWhenTall() {
            for (let i = 0; i < 3; ++i) home.layoutModel.addTodayWidget("calendar", "large")
            home.goToPage(-1)
            settle()
            const today = find(home, "todayPage")
            verify(today.maxScroll > 300)
            drag(200, 700, 200, 300, 10)
            tryVerify(() => today.scrollY > 200, 2000)
            compare(home.pagePosition, -1)
            compare(ShellState.searchOpen, false)
            // scrolled past the top: it springs back
            drag(200, 200, 200, 800, 10)
            tryVerify(() => Math.abs(today.scrollY) < 0.5, 3000)
        }

        function test_todayEditAddsAndRemovesWidgets() {
            home.goToPage(-1)
            settle()
            const today = find(home, "todayPage")
            const n = home.layoutModel.layout.today.length
            tapItem(find(home, "todayEdit"))
            verify(today.editing)
            const add = find(home, "todayAdd")
            tryVerify(() => add.opacity > 0.99)
            tapItem(add)
            verify(home.pickerOpen)
            compare(home.pickerTarget, "today")
            find(home, "widgetPicker").addRequested("weather", "small")
            compare(home.layoutModel.layout.today.length, n + 1)
            home.pickerOpen = false
            wait(50)
            const minus = find(home, "todayMinus")
            tryVerify(() => minus.opacity > 0.95)
            tapItem(minus)
            const dlg = find(home, "removeConfirm")
            verify(dlg.open)
            tryVerify(() => dlg.shown > 0.95)
            tapItem(find(dlg, "confirm_confirm"))
            compare(home.layoutModel.layout.today.length, n)
            tapItem(find(home, "todayEdit"))
            verify(!today.editing)
        }

        // ------------------------------------------------------------ accessibility (HS-13)
        function test_iconsExposeAccessibleNames() {
            home.notificationStore = fakeStore
            fakeStore.badges = ({ "org.tessera.mock.phone": 3 })
            wait(30)
            for (const s of home.slotList) {
                const d = home.delegateOf(s.key)
                verify(d.Accessible.name.length > 0, "name for " + s.key)
                if (s.item.type === "app") compare(d.Accessible.role, Accessible.Button)
            }
            verify(home.delegateOf("app:" + phone).Accessible.description.indexOf("3") >= 0)
            compare(find(home, "pageControl").Accessible.name, "Search")
            home.notificationStore = null
        }

        function test_reduceMotionDisablesJiggleRotation() {
            ShellState.reduceMotion = true
            enterEditMode()
            const box = find(home.delegateOf("app:" + photos), "homeIcon").parent
            for (let i = 0; i < 20; ++i) { compare(box.rotation, 0); wait(15) }
            ShellState.reduceMotion = false
        }

        // ------------------------------------------------------------ external drags (HS-14)
        function test_externalDragPlacesHiddenApp() {
            home.layoutModel.remove("app:" + settings)
            wait(50)
            verify(home.layoutModel.hidden().indexOf(settings) >= 0)
            verify(home.beginExternalDrag("app", settings, Qt.point(200, 640)))
            compare(ShellState.editMode, true)
            compare(home.dragKey, "app:" + settings)
            home.moveExternalDrag(Qt.point(210, 650))
            wait(200)
            home.endExternalDrag()
            compare(home.dragKey, "")
            compare(home.layoutModel.hidden().indexOf(settings), -1)
            compare(home.layoutModel.find("app:" + settings).where, "page")
        }

        // Hold an app in the App Library page and drag: the home screen takes it under the finger.
        function test_dragFromLibraryPlacesApp() {
            const msg = "org.tessera.mock.messages"
            home.layoutModel.remove("app:" + msg)
            wait(50)
            verify(home.layoutModel.hidden().indexOf(msg) >= 0)
            ShellState.appLibraryOpen = true
            settle()
            const lib = find(home, "appLibraryPage")
            const icon = find(find(lib, "card_social"), "bigIcon0")
            compare(icon.appId, msg)
            wait(50)
            const c = icon.mapToItem(root, icon.width / 2, icon.height / 2)
            mousePress(root, c.x, c.y)
            wait(650)
            verify(lib.menuOpen)
            mouseMove(root, c.x + 12, c.y + 12)
            mouseMove(root, c.x + 30, c.y + 30)
            compare(home.dragKey, "app:" + msg)
            compare(ShellState.editMode, true)
            compare(ShellState.appLibraryOpen, false)
            verify(!lib.menuOpen)
            tryVerify(() => Math.abs(home.pagePosition - (home.layoutModel.pageCount - 1)) < 0.01, 3000)
            verify(lib.visible)                                  // keeps the finger while it is off screen
            mouseMove(root, 200, 500)
            wait(200)
            mouseRelease(root, 200, 500)
            compare(home.dragKey, "")
            compare(home.layoutModel.hidden().indexOf(msg), -1)
            compare(home.layoutModel.find("app:" + msg).where, "page")
            compare(launchSpy.count, 0)
            tryVerify(() => !lib.visible, 3000)
        }

        // ------------------------------------------------------------ badges
        function test_badgeCountsFromNotificationStore() {
            const d = home.delegateOf("app:" + phone)
            compare(find(d, "appBadge").visible, false)
            home.notificationStore = fakeStore
            fakeStore.badges = ({ "org.tessera.mock.phone": 3, "org.tessera.mock.photos": 120 })
            wait(30)
            const b = find(d, "appBadge")
            verify(b.visible)
            compare(b.count, 3)
            compare(b.label, "3")
            compare(find(home.delegateOf("app:" + photos), "appBadge").label, "99+")
            enterEditMode()
            tryVerify(() => !find(d, "appBadge").visible)       // hidden while editing
            home.notificationStore = null
        }
        QtObject { id: fakeStore; property var badges: ({}) }

        // ------------------------------------------------------------ Settings > Home Screen, live
        function test_settingsAppLabelsAndBadgesApplyLive() {
            verify(ExternalSettings.begin())
            const d = home.delegateOf("app:" + phone)
            const label = find(home.delegateOf("app:" + photos), "homeLabel")   // the phone sits in the dock: no label
            tryVerify(() => label.visible)
            home.notificationStore = fakeStore
            fakeStore.badges = ({ "org.tessera.mock.phone": 3 })
            tryVerify(() => find(d, "appBadge").visible)
            ExternalSettings.writeJson("home.labels", false)
            tryVerify(() => !label.visible, 3000 * Session.timeoutScale)
            ExternalSettings.writeJson("home.badges", false)
            tryVerify(() => !find(d, "appBadge").visible, 3000 * Session.timeoutScale)
            ExternalSettings.writeJson("home.labels", true)
            ExternalSettings.writeJson("home.badges", true)
            tryVerify(() => label.visible && find(d, "appBadge").visible, 3000 * Session.timeoutScale)
            home.notificationStore = null
            ExternalSettings.end()
        }

        // New apps go to the last page ("Home Screen") or only into the App Library, as Settings says.
        function test_settingsAppNewAppsDestinationAppliesLive() {
            verify(ExternalSettings.begin())
            const store = home.layoutModel
            const gone = L.allAppIds(store.layout)[3]
            // Pretend the app was installed after the layout was saved: on no page and not hidden.
            function forget() {
                const next = JSON.parse(JSON.stringify(store.layout))
                next.pages = next.pages.map(p => p.filter(i => !(i.type === "app" && i.appId === gone)))
                next.hidden = next.hidden.filter(id => id !== gone)
                store.commit(next)
            }
            ExternalSettings.writeJson("home.newApps", "library")
            tryVerify(() => !LiveSettings.newAppsToHome, 3000 * Session.timeoutScale)
            forget()
            store.reconcile()
            verify(store.layout.hidden.indexOf(gone) >= 0)
            verify(L.allAppIds(store.layout).indexOf(gone) < 0)
            ExternalSettings.writeJson("home.newApps", "home")
            tryVerify(() => LiveSettings.newAppsToHome, 3000 * Session.timeoutScale)
            forget()
            store.reconcile()
            verify(store.layout.hidden.indexOf(gone) < 0)
            verify(L.allAppIds(store.layout).indexOf(gone) >= 0)
            ExternalSettings.end()
        }

        // ------------------------------------------------------------ misc
        function test_launchFromLibraryForwardsSignal() {
            ShellState.appLibraryOpen = true
            settle()
            const lib = find(home, "appLibraryPage")
            verify(lib.visible)
            lib.launchRequested("org.tessera.mock.notes")
            compare(launchSpy.count, 1)
        }

        function test_writesOnlyDeclaredState() {
            // goHome() while editing leaves edit mode and the grid tidy
            enterEditMode()
            ShellState.goHome()
            compare(ShellState.editMode, false)
        }
    }

    // ================================================================ layout logic (pure)
    TestCase {
        name: "HomeLayout"
        when: windowShown

        function apps(n) {
            const out = []
            for (let i = 0; i < n; ++i) out.push({ appId: "a" + i, name: "App " + i })
            return out
        }
        function ids(l, p) { return l.pages[p].map(i => i.appId || i.id) }

        function test_defaultLayoutFillsPagesAndDock() {
            const l = L.defaultLayout(apps(30).concat([{ appId: "org.x.phone", name: "Phone" }, { appId: "org.x.camera", name: "Camera" }]))
            compare(l.dock.map(d => d.appId), ["org.x.phone", "org.x.camera"])
            compare(l.pages.length, 2)
            compare(l.pages[0].length, 24)
            compare(L.allAppIds(l).length, 32)
        }

        function test_defaultDockFindsPostmarketosApps() {
            const l = L.defaultLayout([
                { appId: "org.gnome.Settings", name: "Settings", categories: ["Settings"] },
                { appId: "org.gnome.Calls", name: "Calls", genericName: "Phone Calls", categories: ["GNOME", "GTK", "Telephony"] },
                { appId: "sm.puri.Chatty", name: "Chats", categories: ["Network", "Chat", "InstantMessaging"], keywords: ["sms", "mms"] },
                { appId: "firefox-esr", name: "Firefox ESR", categories: ["Network", "WebBrowser"] },
                { appId: "org.postmarketos.Megapixels", name: "Megapixels", categories: ["GTK", "Graphics"] }])
            compare(l.dock.map(d => d.appId), ["org.gnome.Calls", "sm.puri.Chatty", "firefox-esr", "org.postmarketos.Megapixels"])
            compare(l.pages[0].map(i => i.appId), ["org.gnome.Settings"])
            // by id alone, without categories
            const m = L.defaultLayout([{ appId: "org.kde.plasma.dialer", name: "Dialer" }, { appId: "org.kde.spacebar", name: "Spacebar" },
                                       { appId: "org.gnome.Epiphany", name: "Web" }, { appId: "org.gnome.Snapshot", name: "Snapshot" }])
            compare(m.dock.length, 4)
            // genericName / keywords
            const g = L.defaultLayout([{ appId: "org.x.cam", name: "Foo", genericName: "Camera" }])
            compare(g.dock.map(d => d.appId), ["org.x.cam"])
            // a gallery that merely lists "camera" as a keyword never takes the slot from the
            // camera app, whichever comes first
            const gallery = { appId: "org.x.Photos", name: "Photos", keywords: ["photos", "camera"] }
            const cam = { appId: "org.x.Camera", name: "Camera", keywords: ["camera"] }
            compare(L.defaultLayout([gallery, cam]).dock.map(d => d.appId), ["org.x.Camera"])
            compare(L.defaultLayout([cam, gallery]).dock.map(d => d.appId), ["org.x.Camera"])
        }

        function test_unhidePlacesAppBack() {
            let l = L.defaultLayout(apps(4))
            l = L.remove(l, "app:a1")
            compare(l.hidden, ["a1"])
            const u = L.unhide(l, "a1", 0, ["a0", "a1", "a2", "a3"])
            compare(u.hidden, [])
            compare(ids(u, 0), ["a0", "a2", "a3", "a1"])
            compare(L.unhide(l, "a1", 0, ["a0"]), l)                  // not installed: unchanged
        }

        function test_packFlowsWidgetsFirstFit() {
            const items = [{ id: "app:a", type: "app", appId: "a" }, { id: "w", type: "widget", widget: "X", size: "medium" },
                           { id: "app:b", type: "app", appId: "b" }]
            const r = L.pack(items)
            compare(r.slots[0].row, 0); compare(r.slots[0].col, 0)
            compare(r.slots[1].row, 1); compare(r.slots[1].w, 4)       // 4x2 does not fit beside the icon
            compare(r.slots[2].row, 0); compare(r.slots[2].col, 1)     // b fills the gap beside a
            compare(r.overflow.length, 0)
        }

        // A short screen has fewer rows per page: pages spill earlier, widgets still fit (>= 4 rows),
        // and a layout saved on a taller screen is re-flowed without losing an item.
        function test_fewerRowsPerPage() {
            const rows0 = L.ROWS
            try {
                L.setRows(4)
                compare(L.ROWS, 4)
                const items = []
                for (let i = 0; i < 20; ++i) items.push(L.appItem("a" + i))
                const r = L.pack(items)
                compare(r.slots.length, 16)
                compare(r.overflow.length, 4)
                const big = L.pack([{ id: "w", type: "widget", widget: "X", size: "large" }])
                compare(big.overflow.length, 0)                 // 4x4 still fits
                const l = { version: 1, nextId: 1, hidden: [], dock: [], pages: [items.slice(0, 20)] }
                const n = L.normalize(l)
                compare(n.pages.length, 2)
                compare(n.pages[0].length, 16)
                compare(n.pages[1].length, 4)
                L.setRows(2)                                     // never below the large widget's height
                compare(L.ROWS, 4)
                L.setRows(9)
                compare(L.ROWS, 6)
            } finally {
                L.setRows(rows0)
            }
        }

        function test_reconcileAddsNewDropsRemoved() {
            let l = L.defaultLayout(apps(6))
            l = L.createFolder(l, "app:a0", "app:a1", "F")
            const out = L.reconcile(l, ["a0", "a2", "a3", "a4", "a5", "a6"])   // a1 uninstalled, a6 new
            const all = L.allAppIds(out)
            verify(all.indexOf("a1") < 0)
            verify(all.indexOf("a6") >= 0)
            compare(all.length, 6)
            compare(out.pages[0].filter(i => i.type === "folder").length, 0)   // a folder left with one app dissolves
            verify(L.find(out, "app:a0").where === "page")
            // removed-by-user apps are not re-added as "new"
            const r = L.remove(out, "app:a3")
            compare(L.allAppIds(L.reconcile(r, ["a0", "a2", "a3", "a4", "a5", "a6"])).indexOf("a3"), -1)
        }

        function test_folderOfOneDissolves() {
            let l = L.defaultLayout(apps(6))
            l = L.createFolder(l, "app:a0", "app:a1", "F")
            const fid = l.pages[0].filter(it => it.type === "folder")[0].id
            const pos = l.pages[0].findIndex(it => it.id === fid)
            const out = L.move(l, "app:a1", 0, 0)
            compare(out.pages[0].filter(it => it.type === "folder").length, 0)
            verify(L.find(out, "app:a0").where === "page")
            const out2 = L.remove(l, "app:a0")
            compare(out2.pages[0].filter(it => it.type === "folder").length, 0)
            verify(L.find(out2, "app:a1").where === "page")
            const stored = JSON.parse(JSON.stringify(l))
            stored.pages[0][pos].apps = ["a0"]
            const fixed = L.reconcile(stored, ["a0", "a1", "a2", "a3"])
            compare(fixed.pages[0].filter(it => it.type === "folder").length, 0)
            verify(L.find(fixed, "app:a0").where === "page")
        }

        function test_folderCreateAddRemoveRules() {
            let l = L.defaultLayout(apps(12))
            l = L.createFolder(l, "app:a0", "app:a1", "F")
            const fid = l.pages[0][0].id
            compare(l.pages[0][0].apps, ["a0", "a1"])
            for (let i = 2; i < 12; ++i) l = L.addToFolder(l, fid, "app:a" + i)
            compare(l.pages[0][0].apps.length, 12)                       // folders page in 9s, far past one page
            l = L.move(l, "app:a3", 0, 5)
            compare(L.find(l, "app:a3").where, "page")
            compare(l.pages[0][0].apps.indexOf("a3"), -1)
            // removing a folder takes its apps off the Home Screen (they stay in the App Library)
            l = L.remove(l, fid)
            compare(L.allAppIds(l).indexOf("a0"), -1)
            verify(l.hidden.indexOf("a0") >= 0)
            verify(L.allAppIds(l).indexOf("a3") >= 0)
            // capped at 15 pages of 9
            compare(L.FOLDER_MAX, 135)
            let big = L.defaultLayout(apps(140))
            big = L.createFolder(big, "app:a0", "app:a1", "F")
            const bid = big.pages[0][0].id
            for (let i = 2; i < 140; ++i) big = L.addToFolder(big, bid, "app:a" + i)
            compare(big.pages[0][0].apps.length, 135)
            compare(L.find(big, "app:a139").where, "page")
        }

        function test_dockCapacity() {
            let l = L.defaultLayout(apps(8))
            for (let i = 0; i < 6; ++i) l = L.moveToDock(l, "app:a" + i, 0)
            compare(l.dock.length, 4)
            compare(L.allAppIds(l).length, 8)
        }

        function test_overflowSpillsToNewPage() {
            let l = L.defaultLayout(apps(24))
            compare(l.pages.length, 1)
            l = L.addWidget(l, "clock", "small", 0)
            compare(l.pages.length, 2)
            compare(l.pages[1].length, 4)
        }
    }

    // ================================================================ persistence
    HomeLayoutModel { id: disk; persist: true; filePath: "/tmp/tessera-hs-test-" + Math.random().toString(36).slice(2) + ".json" }

    TestCase {
        name: "HomeLayoutPersistence"
        when: windowShown

        function test_roundTripAndReconcile() {
            disk.load()
            const first = disk.layout.pages[0][0].id
            disk.createFolder(first, disk.layout.pages[0][1].id)
            disk.renameFolder(disk.layout.pages[0][0].id, "Saved")
            disk.addWidget("clock", "small", 0)
            disk.flush()
            const again = Qt.createQmlObject('import Tessera.HomeScreen; HomeLayoutModel { persist: true }', disk, "again")
            again.filePath = disk.filePath
            again.load()
            compare(JSON.stringify(again.layout), JSON.stringify(disk.layout))
            verify(again.layout.pages[0].some(i => i.type === "folder" && i.name === "Saved"))
            verify(again.layout.pages[0].some(i => i.type === "widget"))
            // a layout that mentions an app that is not installed drops it; unknown installed apps are appended
            const stale = JSON.parse(JSON.stringify(again.layout))
            stale.pages[0].push({ id: "app:org.gone.app", type: "app", appId: "org.gone.app" })
            const before = L.allAppIds(stale).length
            const fixed = L.reconcile(stale, again.installedIds().slice(1))
            verify(L.allAppIds(fixed).indexOf("org.gone.app") < 0)
            verify(L.allAppIds(fixed).length < before)
            again.destroy()
        }

        function test_todayLayoutPersists() {
            disk.load()
            const n = disk.layout.today.length
            disk.addTodayWidget("battery", "medium")
            disk.flush()
            const again = Qt.createQmlObject('import Tessera.HomeScreen; HomeLayoutModel { persist: true }', disk, "today")
            again.filePath = disk.filePath
            again.load()
            compare(again.layout.today.length, n + 1)
            compare(again.layout.today[0].widget, "battery")          // new widgets go on top
            compare(again.layout.today[0].size, "medium")
            again.destroy()
        }

        function test_corruptFileFallsBackToDefault() {
            const bad = Qt.createQmlObject('import Tessera.HomeScreen; HomeLayoutModel { persist: true }', disk, "bad")
            const f = Qt.createQmlObject('import Tessera.HomeScreen; LayoutFile { }', disk, "f")
            f.path = "/tmp/tessera-hs-test-corrupt.json"
            verify(f.save("{ not json"))
            ignoreWarning(/ignoring unreadable layout file/)
            bad.filePath = f.path
            bad.load()
            compare(bad.layout.dock.length, 4)
            verify(bad.appIds().length > 10)
            f.remove()
            bad.destroy()
            f.destroy()
        }

        function test_ephemeralNeverWrites() {
            const m = Qt.createQmlObject('import Tessera.HomeScreen; HomeLayoutModel { persist: false; filePath: "/tmp/tessera-hs-never.json" }', disk, "eph")
            const f = Qt.createQmlObject('import Tessera.HomeScreen; LayoutFile { path: "/tmp/tessera-hs-never.json" }', disk, "f2")
            f.remove()
            m.load()
            m.move(m.layout.pages[0][0].id, 0, 3)
            m.flush()
            compare(f.load(), "")
            m.destroy()
            f.destroy()
        }

        function cleanupTestCase() { disk._file.remove() }
    }
}
