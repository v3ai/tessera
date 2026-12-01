import QtQuick
import QtTest
import Tessera.Core
import Tessera.HomeScreen
import "../qml/HomeLayout.js" as L

Item {
    id: root
    width: 393
    height: 851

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
                if (Math.abs(d.y - d.targetY) > 0.5 || Math.abs(d.x - d.targetX) > 0.5) return false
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
            home.addWidget("WeatherWidget", "large")   // a 4x4 widget pushes the icons onto page 2
            wait(50)
            verify(home.layoutModel.pageCount >= 2)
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
            // 4 columns, 62 pt icons, dock below the grid
            const a = home.iconRect(photos), b = home.iconRect(settings)
            compare(a.width, Theme.iconSize.app)
            fuzzyCompare(b.x - a.x, home.cellW, 0.5)
            compare(a.y, b.y)
            verify(home.iconRect(phone).y > home.iconRect(clock).y)
            // five rows fit, the sixth row still lies above the page dots
            verify(home.gridY0 + 6 * home.rowH < find(home, "pageDots").y)
            verify(find(home, "dock").visible)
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
            // tapping a dot goes to its page
            mouseClick(root, dots.x + dots.pitch * 0.5, dots.y + dots.height / 2)
            settle()
            compare(ShellState.homePage, 0)
            // scrubbing along the dots
            const y = dots.y + dots.height / 2
            drag(dots.x + dots.pitch * 0.5, y, dots.x + dots.pitch * 1.5, y, 6)
            settle()
            compare(ShellState.homePage, 1)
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

        function test_shortPullDoesNotOpenSearch() {
            drag(200, 300, 200, 340, 5)
            compare(ShellState.searchOpen, false)
            compare(ShellState.searchProgress, 0)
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
            verify(hi <= 1.51 && lo >= -1.51, "within +-1.5 deg: " + lo + " .. " + hi)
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

        function test_todayPageSharesGridEdges() {
            const today = find(home, "todayPage")
            const hosts = []
            const walk = (it) => { if (it.objectName === "todayWidget") hosts.push(it); for (const k of it.children) walk(k) }
            walk(today)
            compare(hosts.length, 4)
            const right = hosts.map(h => Math.round((h.x + h.width) * 10) / 10)
            compare(right[1], right[2])                               // small widget edge == medium widget edge
            compare(hosts[0].x, hosts[2].x)
            fuzzyCompare(hosts[0].width, hosts[0].height, 0.5)        // square 2x2
            fuzzyCompare(hosts[0].x, home.width - (hosts[2].x + hosts[2].width), 0.6)      // symmetric margins
        }

        // ------------------------------------------------------------ widgets
        function test_widgetsOccupyGridSpans() {
            home.addWidget("ClockWidget", "small")
            home.addWidget("WeatherWidget", "medium")
            wait(100)
            const slots = home.slotList.filter(s => s.item.type === "widget")
            compare(slots.length, 2)
            const sizes = slots.map(s => s.w + "x" + s.h).sort()
            compare(sizes, ["2x2", "4x2"])
            for (const s of slots) {
                const d = home.delegateOf(s.key)
                fuzzyCompare(d.width, s.w * home.cellW, 0.5)
                fuzzyCompare(d.height, s.h * home.rowH, 0.5)
                // the frame uses square cells, like Tessera.Widgets' WidgetFrame
                const f = find(d, "widgetHost")
                fuzzyCompare(f.width, s.w * home.cellW - home.widgetGap, 0.5)
                fuzzyCompare(f.height, s.h * home.cellW - home.widgetGap, 0.5)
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

        function test_widgetRemovedByMinus() {
            home.addWidget("ClockWidget", "small")
            wait(50)
            enterEditMode()
            const key = home.slotList.find(s => s.item.type === "widget").key
            const m = find(home.delegateOf(key), "minusBadge")
            tryVerify(() => m.opacity > 0.95)
            const c = m.mapToItem(root, 12, 12)
            mouseClick(root, c.x, c.y)
            verify(home.slotList.every(s => s.item.type !== "widget"))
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
            tryVerify(() => !label.visible, 1000 * Session.timeoutScale)
            ExternalSettings.writeJson("home.badges", false)
            tryVerify(() => !find(d, "appBadge").visible, 1000 * Session.timeoutScale)
            ExternalSettings.writeJson("home.labels", true)
            ExternalSettings.writeJson("home.badges", true)
            tryVerify(() => label.visible && find(d, "appBadge").visible, 1000 * Session.timeoutScale)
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
            tryVerify(() => !LiveSettings.newAppsToHome, 1000 * Session.timeoutScale)
            forget()
            store.reconcile()
            verify(store.layout.hidden.indexOf(gone) >= 0)
            verify(L.allAppIds(store.layout).indexOf(gone) < 0)
            ExternalSettings.writeJson("home.newApps", "home")
            tryVerify(() => LiveSettings.newAppsToHome, 1000 * Session.timeoutScale)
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

        function test_reconcileAddsNewDropsRemoved() {
            let l = L.defaultLayout(apps(6))
            l = L.createFolder(l, "app:a0", "app:a1", "F")
            const out = L.reconcile(l, ["a0", "a2", "a3", "a4", "a5", "a6"])   // a1 uninstalled, a6 new
            const all = L.allAppIds(out)
            verify(all.indexOf("a1") < 0)
            verify(all.indexOf("a6") >= 0)
            compare(all.length, 6)
            compare(out.pages[0][out.pages[0].findIndex(i => i.type === "folder")].apps, ["a0"])
            // removed-by-user apps are not re-added as "new"
            const r = L.remove(out, "app:a3")
            compare(L.allAppIds(L.reconcile(r, ["a0", "a2", "a3", "a4", "a5", "a6"])).indexOf("a3"), -1)
        }

        function test_folderCreateAddRemoveRules() {
            let l = L.defaultLayout(apps(12))
            l = L.createFolder(l, "app:a0", "app:a1", "F")
            const fid = l.pages[0][0].id
            compare(l.pages[0][0].apps, ["a0", "a1"])
            for (let i = 2; i < 12; ++i) l = L.addToFolder(l, fid, "app:a" + i)
            compare(l.pages[0][0].apps.length, L.FOLDER_MAX)             // capped at 9
            compare(L.find(l, "app:a11").where, "page")                  // the rest stayed on the grid
            l = L.move(l, "app:a3", 0, 5)
            compare(L.find(l, "app:a3").where, "page")
            compare(l.pages[0][0].apps.indexOf("a3"), -1)
            // dissolving a folder returns its apps
            l = L.remove(l, fid)
            verify(L.allAppIds(l).indexOf("a0") >= 0)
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
            l = L.addWidget(l, "ClockWidget", "small", 0)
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
            disk.addWidget("ClockWidget", "small", 0)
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
