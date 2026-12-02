import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Photos

// Behaviour of the Photos UI against the deterministic mock library: touches in, state out.
TestCase {
    id: tc
    name: "Photos"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: hostComp
        Item {
            id: host
            width: 393
            height: 807
            property alias stack: st
            property alias viewer: v
            NavigationStack {
                id: st
                anchors.fill: parent
                initialItem: Component { LibraryPage { } }
            }
            PhotoViewer {
                id: v
                anchors.fill: parent
                z: 100
            }
            Component.onCompleted: UiHost.viewer = v
        }
    }
    Component {
        id: albumsComp
        Item {
            width: 393
            height: 807
            property alias stack: st
            NavigationStack {
                id: st
                anchors.fill: parent
                initialItem: Component { AlbumsPage { } }
            }
            PhotoViewer {
                id: v
                anchors.fill: parent
                z: 100
            }
            Component.onCompleted: UiHost.viewer = v
        }
    }

    function findChild(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    // Click the centre of `item` (any depth) in `host` coordinates.
    function tap(host, item) {
        const p = item.mapToItem(host, item.width / 2, item.height / 2)
        mouseClick(host, p.x, p.y)
    }
    // A finger tap (touch events carry no double-click: TapHandler counts taps itself).
    function touchTap(item, x, y) {
        const te = touchEvent(item)
        te.press(0, item, x, y).commit()
        te.release(0, item, x, y).commit()
    }
    function drag(host, x0, y0, x1, y1, steps) {
        mousePress(host, x0, y0)
        for (let i = 1; i <= steps; ++i)
            mouseMove(host, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps, 80)
        mouseRelease(host, x1, y1)
    }
    function makeHost() {
        const h = createTemporaryObject(hostComp, tc)
        verify(h)
        // the page scrolls to the newest photos shortly after it is created: wait for it
        const grid = findChild(h, "allGrid")
        tryVerify(() => grid.contentY > 1000, 4000)
        wait(150)
        return h
    }
    // Opens the viewer on the grid cell `index` of the library page.
    function openViewerAt(host, index) {
        const grid = findChild(host, "allGrid")
        verify(grid)
        // centred: a row at the very top would sit under the nav bar (and its Select button)
        grid.positionViewAtIndex(index, GridView.Center)
        wait(150)
        tryVerify(() => findChild(grid, "cell" + index) !== null, 3000)
        wait(50)
        tap(host, findChild(grid, "cell" + index))
        tryCompare(host.viewer, "openProgress", 1, 4000)
        return grid
    }

    function cleanup() {
        wait(800)       // let running springs settle before the temporary objects go
    }

    function init() {
        Library.reset()
        UiHost.hiddenPath = ""
        UiHost.tabsHidden = false
    }

    function test_mockLibraryFillsTheGrid() {
        const host = makeHost()
        compare(Library.count, 220)
        const grid = findChild(host, "allGrid")
        compare(grid.count, 220)
        compare(grid.columns, 5)
        compare(grid.columnLevels, [3, 5, 9, 13])
        // The timeline starts at the newest photos, so the first cells are far down.
        tryVerify(() => grid.contentY > 1000, 2000)
        verify(findChild(host, "levelControl"))
    }

    // Performance guard: thumbnails are decoded at the largest cell size (in points), not at a
    // fixed pixel size several times what a cell shows.
    function test_thumbnailsAreRequestedAtCellSize() {
        const host = makeHost()
        const grid = findChild(host, "allGrid")
        tryVerify(() => findChild(grid, "cell219") !== null, 2000)
        const cell = findChild(grid, "cell219")
        let img = null
        const stack = [cell]
        while (stack.length && !img) {
            const it = stack.pop()
            if (String(it).indexOf("QQuickImage") === 0)
                img = it
            for (let i = 0; i < it.children.length; ++i)
                stack.push(it.children[i])
        }
        verify(img)
        compare(img.sourceSize.width, UiHost.thumbSize)
        verify(UiHost.thumbSize >= grid.width / 3 - 2, "sharp at the 3-column level")
        verify(UiHost.thumbSize <= 160)
    }

    function test_zoomLevels() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        compare(page.level, 2)
        tap(host, findChild(host, "segment0"))
        compare(page.level, 0)
        tryCompare(findChild(host, "yearsView"), "opacity", 1, 3000)
        compare(findChild(host, "allGrid").visible, false, "the grid fades out")
        const card = findChild(host, "yearCard" + (Library.years.length - 1)) // the list starts at the newest year
        verify(card)
        tap(host, card)
        compare(page.level, 1)
        const months = findChild(host, "monthsView")
        tryCompare(months, "opacity", 1, 3000)
        // Tapping a month lands in the grid at that month.
        const visibleIndex = months.indexAt(196, months.contentY + 300)
        verify(visibleIndex >= 0)
        const month = findChild(host, "monthCard" + visibleIndex)
        verify(month)
        tap(host, month)
        compare(page.level, 2)
        const grid = findChild(host, "allGrid")
        tryCompare(grid, "opacity", 1, 3000)
        tryVerify(() => grid.contentY > 0 && grid.contentY < 5300, 2000)
        // and back out with the control
        tap(host, findChild(host, "segment1"))
        compare(page.level, 1)
    }

    function test_gridCellsAndViewerBarAreAccessible() {
        const host = makeHost()
        openViewerAt(host, 0)
        const grid = findChild(host, "allGrid")
        const cell = findChild(grid, "cell0")
        compare(cell.Accessible.role, Accessible.Button)
        verify(cell.Accessible.name !== "")
        for (const n of ["viewerShare", "viewerFavorite", "viewerInfo", "viewerDelete"]) {
            const b = findChild(host, n)
            verify(b, n)
            compare(b.Accessible.role, Accessible.Button)
            verify(b.Accessible.name !== "", n)
        }
    }

    function test_viewerOpensSwipesAndFavorites() {
        const host = makeHost()
        const grid = openViewerAt(host, 12)
        const v = host.viewer
        verify(v.isOpen)
        compare(v.index, 12)
        const path12 = grid.model.pathAt(12)
        compare(UiHost.hiddenPath, path12)
        compare(findChild(v, "viewerTitle").text.length > 0, true)

        // swipe left: next photo
        drag(host, 330, 400, 60, 400, 6)
        tryCompare(v, "index", 13, 3000)
        tryVerify(() => !findChild(v, "viewerPager").moving, 3000)
        compare(UiHost.hiddenPath, grid.model.pathAt(13))
        // and back
        drag(host, 60, 400, 330, 400, 6)
        tryCompare(v, "index", 12, 3000)
        tryVerify(() => !findChild(v, "viewerPager").moving, 3000)

        // favourite toggles through the bottom bar
        const was = Library.isFavorite(path12)
        tap(host, findChild(v, "viewerFavorite"))
        compare(Library.isFavorite(path12), !was)
        wait(700)
        tap(host, findChild(v, "viewerFavorite"))
        compare(Library.isFavorite(path12), was)

        // a single tap hides the bars, another brings them back
        mouseClick(host, 196, 400)
        tryVerify(() => findChild(v, "viewerTopBar").parent.opacity < 0.05, 3000)
        wait(500)
        mouseClick(host, 196, 400)
        tryVerify(() => findChild(v, "viewerTopBar").parent.opacity > 0.95, 3000)
    }

    function test_doubleTapZoomsAndBack() {
        const host = makeHost()
        openViewerAt(host, 20)
        const v = host.viewer
        const pager = findChild(v, "viewerPager")
        tryVerify(() => pager.currentItem && pager.currentItem.ready, 4000)
        verify(!pager.currentItem.zoomed)
        mouseClick(host, 196, 400)
        wait(60)
        mouseClick(host, 196, 400)
        tryVerify(() => pager.currentItem.zoomed, 3000)
        tryVerify(() => pager.currentItem.zoom > 2.4, 3000)
        // while zoomed the pager does not page
        verify(!pager.interactive)
        wait(400)
        mouseClick(host, 196, 400)
        wait(60)
        mouseClick(host, 196, 400)
        tryVerify(() => !pager.currentItem.zoomed, 3000)
        verify(pager.interactive)
    }

    // A two-finger pinch about (cx, cy): the fingers start `d0` apart (horizontal) and end `d1` apart.
    // restMs: hold the fingers still before lifting (no release velocity left).
    function pinchTouch(item, cx, cy, d0, d1, steps, restMs) {
        const te = touchEvent(item)
        te.press(0, item, cx - d0 / 2, cy).press(1, item, cx + d0 / 2, cy).commit()
        for (let i = 1; i <= steps; ++i) {
            const d = d0 + (d1 - d0) * i / steps
            te.move(0, item, cx - d / 2, cy).move(1, item, cx + d / 2, cy).commit()
        }
        if (restMs)
            wait(restMs)
        te.release(0, item, cx - d1 / 2, cy).release(1, item, cx + d1 / 2, cy).commit()
    }

    // A pinch changes the column count one level at a time, never Years / Months / All.
    function test_pinchChangesColumnsNotLevel() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        const grid = findChild(host, "allGrid")
        compare(page.level, 2)
        compare(grid.columns, 5)
        pinchTouch(host, 196, 400, 160, 40, 8)       // pinch in: smaller cells
        tryCompare(grid, "columns", 9, 3000)
        compare(page.level, 2)
        tryVerify(() => Math.abs(grid.visualScale - 1) < 0.002, 3000)
        pinchTouch(host, 196, 300, 60, 330, 16)      // spread: one level back, not two
        tryCompare(grid, "columns", 5, 3000)
        compare(page.level, 2)
        tryVerify(() => Math.abs(grid.visualScale - 1) < 0.002, 3000)
        // A small pinch springs back. It rests before the release: the page measures the pinch
        // velocity in wall-clock time, and under load a few quick moves read as a fling.
        pinchTouch(host, 196, 400, 150, 170, 4, 150)
        wait(100)
        compare(grid.columns, 5)
        tryVerify(() => Math.abs(grid.visualScale - 1) < 0.002, 3000)
        // On Months a pinch does nothing.
        tap(host, findChild(host, "segment1"))
        compare(page.level, 1)
        wait(600)
        pinchTouch(host, 196, 400, 60, 330, 16)
        wait(300)
        compare(page.level, 1)
        compare(grid.columns, 5)
    }

    // The photo under the anchor stays in the row under it, at every column level; the choice
    // is remembered.
    function test_columnLevelKeepsAnchor() {
        const host = makeHost()
        const grid = findChild(host, "allGrid")
        grid.contentY -= 900                         // away from the end, so nothing clamps
        wait(100)
        for (const n of [3, 13, 9, 5]) {
            const before = grid.indexAt(200, grid.contentY + 400)
            verify(before >= 0)
            grid.setColumnsAnimated(n, 200, 400)
            compare(grid.columns, n)
            tryVerify(() => Math.abs(grid.visualScale - 1) < 0.002, 3000)
            // same row under y 400, and the photo itself there in its own column
            const col = before % n
            compare(grid.indexAt(col * grid.cellWidth + 1, grid.contentY + 400), before)
            compare(Number(Library.setting("gridColumns", 0)), n)
        }
        compare(grid.gap, 1)
        grid.setColumnsAnimated(13, 200, 400)
        compare(grid.gap, 0.5)
        grid.setColumnsAnimated(3, 200, 400)
        compare(grid.gap, 2)
        // A new library page starts with the remembered columns.
        const host2 = makeHost()
        compare(findChild(host2, "allGrid").columns, 3)
    }

    function test_dateSpanFollowsScroll() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        const label = findChild(host, "dateSpan")
        verify(label)
        // At the end of the timeline the span ends with the newest photo.
        const grid = findChild(host, "allGrid")
        const newest = Qt.formatDate(grid.model.get(grid.count - 1, "date"), "d MMM yyyy")
        tryVerify(() => page.dateSpan.endsWith(newest), 2000, page.dateSpan + " / " + newest)
        verify(page.dateSpan.indexOf(" – ") > 0)
        grid.contentY = grid.originY - grid.topMargin     // the oldest photos (2022)
        tryVerify(() => /2022/.test(page.dateSpan), 2000, page.dateSpan)
        compare(label.text, page.dateSpan)
    }

    function test_pinchZoomsViewerPhotoAndSpringsBack() {
        const host = makeHost()
        openViewerAt(host, 20)
        const pager = findChild(host.viewer, "viewerPager")
        tryVerify(() => pager.currentItem && pager.currentItem.ready, 4000)
        const z = pager.currentItem
        pinchTouch(host, 196, 400, 60, 240, 8)
        tryVerify(() => z.zoomed, 3000)
        verify(z.zoom > 1.2, "spread zooms in, got " + z.zoom)
        verify(z.zoom <= z.maxZoom + 0.5)
        z.resetZoom()
        tryVerify(() => !z.zoomed, 2000)
        pinchTouch(host, 196, 400, 240, 60, 8)       // pinch below 1x rubber-bands back
        tryVerify(() => Math.abs(z.zoom - 1) < 0.02, 3000)
    }

    Component { id: mainComp; PhotosContent { width: 393; height: 807 } }
    function test_tabsSwitchAndRetapReturnsToRoot() {
        const w = createTemporaryObject(mainComp, tc)
        verify(w)
        wait(300)
        compare(w.tab, 0)
        const content = w
        tap(content, tabItem(content, 1))
        compare(w.tab, 1)
        const loader = findChild(content, "albumsLoader")
        tryVerify(() => loader.item !== null, 3000)
        const stack = findChild(content, "albumsStack")
        verify(stack)
        tryCompare(stack, "depth", 1)
        tryVerify(() => findChild(content, "albumCard1") !== null, 3000)
        waitForRendering(content, 1000)
        tap(content, findChild(content, "albumCard1"))
        tryCompare(stack, "depth", 2, 3000)
        tryCompare(stack, "progress", 1, 3000)
        // the tab bar slides away on detail pages
        tryVerify(() => w.tabsGone, 2000)
        w.tab = 0
        compare(findChild(content, "libraryStack").visible, true)
        compare(loader.visible, false)
    }
    // Nothing reads through the tab bar: with the photo grid scrolled under it, every pixel of the
    // bar band away from the tab icons / labels is the chrome colour.
    function test_tabBarOpaque() {
        const content = createTemporaryObject(mainComp, tc)
        verify(content)
        const grid = findChild(content, "allGrid")
        tryVerify(() => grid.contentY > 1000, 4000)
        grid.contentY = grid.contentY / 2          // photos (not the footer) under the bar
        wait(300)
        waitForRendering(content, 2000)
        const cell = grid.itemAt(196, grid.contentY + content.height - KitTheme.tabBarHeight / 2)
        verify(cell && cell.objectName.startsWith("cell"), "a photo lies under the tab bar")
        const bar = findChild(content, "tabBar")
        const img = grabImage(content)
        const want = KitTheme.chromeFill
        const tol = 3 / 255
        let checked = 0
        for (let y = bar.y + 3; y < bar.y + KitTheme.tabBarHeight - 2; y += 4) {
            for (let x = 6; x < bar.width - 6; x += 6) {
                // skip the two tab items (icon + label, centred in each half)
                if (Math.abs(x - bar.width / 4) < 36 || Math.abs(x - bar.width * 3 / 4) < 36)
                    continue
                const c = img.pixel(x, y)
                verify(Math.abs(c.r - want.r) <= tol && Math.abs(c.g - want.g) <= tol && Math.abs(c.b - want.b) <= tol,
                       "pixel " + x + "," + y + " is " + c + ", want the chrome fill " + want)
                ++checked
            }
        }
        verify(checked > 100)
    }
    function tabItem(content, i) {
        return findChild(content, "tab" + i) || findChild(content, "tabButton" + i)
    }

    function test_swipeDownFliesBackIntoTheCell() {
        const host = makeHost()
        const grid = openViewerAt(host, 30)
        const v = host.viewer
        const path = grid.model.pathAt(30)
        drag(host, 196, 300, 210, 620, 6)
        tryVerify(() => !v.visible, 4000)
        compare(UiHost.hiddenPath, "")
        verify(!v.closing)
        // the grid cell shows again
        grid.positionViewAtIndex(30, GridView.Contain)
        tryVerify(() => findChild(grid, "cell30") !== null, 3000)
        const cell = findChild(grid, "cell30")
        compare(cell.opacity, 1)
        compare(grid.model.pathAt(30), path)
    }

    function test_shortDragSpringsBack() {
        const host = makeHost()
        openViewerAt(host, 31)
        const v = host.viewer
        drag(host, 196, 300, 196, 340, 4)
        tryVerify(() => !v.dragging, 3000)
        verify(v.visible && !v.closing)
        compare(v.dragY, 0)
        tryCompare(v, "openProgress", 1, 3000)
    }

    function test_backButtonClosesViewer() {
        const host = makeHost()
        openViewerAt(host, 5)
        tap(host, findChild(host.viewer, "viewerBack"))
        tryVerify(() => !host.viewer.visible, 4000)
        compare(UiHost.hiddenPath, "")
    }

    function test_deleteFromViewerMovesToRecentlyDeleted() {
        const host = makeHost()
        const grid = openViewerAt(host, 40)
        const v = host.viewer
        const path = grid.model.pathAt(40)
        tap(host, findChild(v, "viewerDelete"))
        const sheet = findChild(v, "deleteSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(500)
        tap(host, findChild(sheet, "action0"))
        tryCompare(Library, "count", 219, 2000)
        compare(Library.deletedCount, 5)
        // the viewer stays open on the next photo
        verify(v.visible)
        verify(v.curPath !== path)
    }

    function test_selectModeCountsAndDeletes() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        const grid = findChild(host, "allGrid")
        tap(host, findChild(host, "selectButton"))
        verify(page.selecting)
        compare(page.title, "Select Items")
        grid.positionViewAtIndex(100, GridView.Beginning)
        wait(100)
        tap(host, findChild(grid, "cell100"))
        tap(host, findChild(grid, "cell101"))
        compare(grid.selectionCount, 2)
        compare(page.title, "2 Selected")
        verify(UiHost.tabsHidden)
        tryVerify(() => findChild(host, "selectionBar").y < tc.height - 40, 2000)
        // Favorite both
        tap(host, findChild(host, "barFavorite"))
        verify(!page.selecting)
        verify(Library.isFavorite(grid.model.pathAt(100)))
        verify(Library.isFavorite(grid.model.pathAt(101)))
        verify(!UiHost.tabsHidden)
    }

    // Select mode: a sideways drag paints a range in reading order, starting on a selected cell
    // clears it, and holding near the bottom edge scrolls.
    function test_dragSelectRange() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        const grid = findChild(host, "allGrid")
        tap(host, findChild(host, "selectButton"))
        verify(page.selecting)
        compare(grid.columns, 5)
        // keep the rows clear of the 60 pt autoscroll zones
        grid.positionViewAtIndex(100, GridView.Center)
        wait(150)
        function centre(i) {
            const c = findChild(grid, "cell" + i)
            verify(c, "cell" + i)
            return c.mapToItem(tc, c.width / 2, c.height / 2)
        }
        function dragCells(a, b, steps) {
            const p = centre(a), q = centre(b)
            mousePress(tc, p.x, p.y)
            mouseMove(tc, p.x + 12, p.y, 16)
            mouseMove(tc, p.x + 20, p.y, 16)
            for (let i = 1; i <= steps; ++i)
                mouseMove(tc, p.x + 20 + (q.x - p.x - 20) * i / steps, p.y + (q.y - p.y) * i / steps, 16)
            mouseRelease(tc, q.x, q.y)
        }
        dragCells(100, 106, 8)
        compare(grid.selectionCount, 7)
        for (let i = 100; i <= 106; ++i)
            verify(grid.selection[grid.model.pathAt(i)], "cell " + i)
        compare(page.title, "7 Selected")
        // starting on a selected cell deselects the range it covers
        const q = centre(102), p = centre(100)
        mousePress(tc, q.x, q.y)
        mouseMove(tc, q.x - 12, q.y, 16)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, q.x - 12 + (p.x - q.x + 12) * i / 6, q.y, 16)
        mouseRelease(tc, p.x, p.y)
        compare(grid.selectionCount, 4)
        verify(!grid.selection[grid.model.pathAt(101)])
        verify(grid.selection[grid.model.pathAt(103)])
        // a plain tap still toggles one cell
        const t = centre(110)
        mouseClick(tc, t.x, t.y)
        compare(grid.selectionCount, 5)
        // autoscroll: paint, then hold the finger near the bottom edge
        const y0 = grid.contentY
        const s = centre(115)
        const bottom = grid.mapToItem(tc, 0, grid.height - grid.bottomMargin - 15).y
        mousePress(tc, s.x, s.y)
        mouseMove(tc, s.x + 12, s.y, 16)
        mouseMove(tc, s.x + 20, s.y, 16)
        for (let i = 1; i <= 6; ++i)
            mouseMove(tc, s.x + 20, s.y + (bottom - s.y) * i / 6, 16)
        wait(500)
        verify(grid.contentY > y0 + 150, "contentY " + grid.contentY + " from " + y0)
        mouseRelease(tc, s.x + 20, bottom)
        verify(grid.selectionCount > 10)
        // a vertical drag in select mode scrolls instead of selecting
        const n = grid.selectionCount, y1 = grid.contentY
        const v = grid.mapToItem(tc, grid.width / 2, grid.height / 2)
        mousePress(tc, v.x, v.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, v.x, v.y - 25 * i, 16)
        mouseRelease(tc, v.x, v.y - 200)
        compare(grid.selectionCount, n)
        verify(grid.contentY > y1 + 150)
        tap(host, findChild(host, "selectButton"))
        verify(!page.selecting)
    }

    function test_albumsPageListsAlbumsAndOpensOne() {
        const h = createTemporaryObject(albumsComp, tc)
        verify(h)
        wait(250)
        compare(Library.albums.length, 4)
        const card = findChild(h, "albumCard1")
        verify(card)
        tap(h, card)
        compare(h.stack.depth, 2)
        tryCompare(h.stack, "progress", 1, 3000)
        const page = h.stack.currentPage
        compare(page.title, "High country")
        compare(findChild(page, "collectionGrid").count, 32)
        // Favorites / Deleted collections
        h.stack.pop()
        tryCompare(h.stack, "depth", 1, 3000)
        tap(h, findChild(h, "deletedRow"))
        tryCompare(h.stack, "depth", 2, 3000)
        tryCompare(h.stack, "progress", 1, 3000)
        const del = h.stack.currentPage
        compare(findChild(del, "collectionGrid").count, 4)
        compare(del.isDeleted, true)
    }

    // My Albums is two rows of tiles scrolling sideways; See All lists them in a vertical grid.
    function test_seeAllPushesGrid() {
        const h = createTemporaryObject(albumsComp, tc)
        verify(h)
        wait(250)
        const rows = findChild(h, "albumRows")
        verify(rows)
        compare(rows.flow, GridView.FlowTopToBottom)
        compare(rows.rows, 2)
        const c0 = findChild(h, "albumCard0"), c1 = findChild(h, "albumCard1"), c2 = findChild(h, "albumCard2")
        compare(c0.width, 170)
        compare(c1.x, c0.x)                 // second album under the first
        verify(c1.y > c0.y)
        verify(c2.x > c0.x)                 // third in the next column
        tap(h, findChild(h, "seeAllAlbums"))
        tryCompare(h.stack, "depth", 2, 3000)
        tryCompare(h.stack, "progress", 1, 3000)
        const page = h.stack.currentPage
        compare(page.objectName, "allAlbumsPage")
        const g = findChild(page, "allAlbumsGrid")
        compare(g.count, Library.albums.length)
        tap(h, findChild(page, "allAlbumCard2"))
        tryCompare(h.stack, "depth", 3, 3000)
        tryCompare(h.stack, "progress", 1, 3000)
        compare(h.stack.currentPage.title, Library.albums[2].name)
    }

    // Recently Deleted cells say how long they stay: the mock photo deleted a day ago has 29 days.
    function test_deletedShowsDaysLeft() {
        const h = createTemporaryObject(albumsComp, tc)
        verify(h)
        wait(250)
        tap(h, findChild(h, "deletedRow"))
        tryCompare(h.stack, "depth", 2, 3000)
        tryCompare(h.stack, "progress", 1, 3000)
        const grid = findChild(h.stack.currentPage, "collectionGrid")
        tryCompare(grid, "count", 4, 2000)
        wait(200)
        const texts = []
        for (let i = 0; i < grid.count; ++i) {
            const cell = findChild(grid, "cell" + i)
            verify(cell)
            const label = findChild(cell, "daysLeft")
            verify(label && label.visible)
            texts.push(label.text)
        }
        verify(texts.indexOf("29 days") >= 0, texts.join(", "))
        verify(texts.indexOf("14 days") >= 0, texts.join(", "))
    }

    function test_newAlbumFromSheet() {
        const h = createTemporaryObject(albumsComp, tc)
        wait(250)
        tap(h, findChild(h, "newAlbumButton"))
        const sheet = findChild(h, "newAlbumSheet")
        tryVerify(() => sheet.presented, 2000)
        const create = findChild(h, "createAlbumButton")
        verify(!create.enabled, "needs a name")
        const field = findChild(h, "albumNameField")
        field.text = "Road trip"
        verify(create.enabled)
        wait(500)
        tap(h, create)
        tryVerify(() => Library.albums.length === 5, 2000)
        compare(Library.albums[4].name, "Road trip")
        // we land in the new album
        tryCompare(h.stack, "depth", 2, 3000)
    }

    function test_editorRotatesAndSaves() {
        const host = makeHost()
        const grid = openViewerAt(host, 50)
        const v = host.viewer
        const path = grid.model.pathAt(50)
        tap(host, findChild(v, "viewerEdit"))
        const ed = findChild(v, "photoEditor")
        tryVerify(() => ed.active, 2000)
        wait(300)
        // Auto at full strength from the Adjust tab (double tap resets, so set it directly)
        ed.setValue("au", 100)
        verify(ed.enhance)
        tap(host, findChild(ed, "editTab2"))
        compare(ed.tab, 2)
        tap(host, findChild(ed, "editRotate"))
        compare(ed.rot, 3)
        // narrow the crop: aspect chip Square
        tap(host, findChild(ed, "aspect_Square"))
        verify(ed.cw < 1 || ed.ch < 1)
        verify(Math.abs(ed.cw * ed.rw - ed.ch * ed.rh) < 1)
        tap(host, findChild(ed, "editDone"))
        tryVerify(() => !ed.active, 2000)
        const e = Library.edit(path)
        compare(e.rotation, 3)
        compare(e.adjust.au, 100)
        verify(e.edited)
        // thumbnails follow: the cell's photo is now square-ish in the model
        compare(grid.model.get(50, "edited"), true)
        // Revert (shown because the photo has a saved edit and nothing changed yet) asks first
        tap(host, findChild(v, "viewerEdit"))
        tryVerify(() => ed.active, 2000)
        wait(300)
        const revert = findChild(ed, "editRevert")
        verify(revert.visible)
        tap(host, revert)
        const sheet = findChild(ed, "revertSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(400)
        tap(host, findChild(sheet, "action0"))
        tryVerify(() => !ed.active, 2000)
        verify(!Library.edit(path).edited)
        wait(1500)
    }

    function openEditor(host, index) {
        openViewerAt(host, index)
        tap(host, findChild(host.viewer, "viewerEdit"))
        const ed = findChild(host.viewer, "photoEditor")
        tryVerify(() => ed.active, 2000)
        wait(400)
        return ed
    }

    // Black in both appearances, white / yellow chrome, Adjust / Filters / Crop tabs.
    function test_editorAlwaysDark() {
        const host = makeHost()
        const ed = openEditor(host, 52)
        const bg = findChild(ed, "editorBackground")
        compare(String(bg.color), "#000000")
        compare(ed.tab, 0)
        verify(findChild(ed, "adjustPane").visible)
        tap(host, findChild(ed, "editTab1"))
        const strip = findChild(ed, "filterStrip")
        verify(strip.visible)
        strip.positionViewAtIndex(6, ListView.Center)
        wait(100)
        tap(host, findChild(ed, "filter_mono"))
        compare(ed.filter, "mono")
        verify(ed.spec.endsWith("fmono,100"))
        tap(host, findChild(ed, "editTab2"))
        verify(findChild(ed, "cropTools").visible)
        tap(host, findChild(ed, "editFlip"))
        verify(ed.flip)
        verify(findChild(ed, "cropReset").visible)
        tap(host, findChild(ed, "editDone"))
        tryVerify(() => !ed.active, 2000)
        const e = Library.edit(grid(host).model.pathAt(52))
        verify(e.flip)
        compare(e.filter, "mono")
        wait(1200)
    }
    function grid(host) { return findChild(host, "allGrid") }

    // Exposure: dragging the ruler 48 pt to the left raises it by 20.
    function test_adjustDial() {
        const host = makeHost()
        const ed = openEditor(host, 53)
        const tool = findChild(ed, "adjustTool_ex")
        verify(tool)
        tap(host, tool)
        compare(ed.tool, 1)
        tryCompare(findChild(ed, "adjustName"), "text", "EXPOSURE")
        const dial = findChild(ed, "adjustDial")
        const p = dial.mapToItem(host, dial.width / 2, dial.height / 2)
        drag(host, p.x, p.y, p.x - 48, p.y, 6)
        wait(400)
        verify(Math.abs(ed.value("ex") - 20) <= 1, "exposure " + ed.value("ex"))
        verify(ed.changed)
        verify(ed.spec.indexOf("aex+") >= 0)
        // the tool shows its number instead of the glyph
        tryVerify(() => findChild(ed, "editPreview").source.indexOf("aex") >= 0, 2000)
        // double tap resets
        const tp = tool.mapToItem(host, tool.width / 2, tool.height / 2)
        mouseDoubleClickSequence(host, tp.x, tp.y)
        compare(ed.value("ex"), 0)
        verify(!ed.changed)
        tap(host, findChild(ed, "editCancel"))      // nothing changed: leaves right away
        tryVerify(() => !ed.active, 2000)
        wait(1200)
    }

    function test_cancelWithChangesAsks() {
        const host = makeHost()
        const ed = openEditor(host, 54)
        const path = grid(host).model.pathAt(54)
        ed.setValue("sa", -100)
        verify(ed.changed)
        tap(host, findChild(ed, "editCancel"))
        const sheet = findChild(ed, "discardSheet")
        tryVerify(() => sheet.presented, 2000)
        verify(ed.active, "still editing while the sheet asks")
        wait(400)
        tap(host, findChild(sheet, "action0"))      // Discard Changes
        tryVerify(() => !ed.active, 2000)
        verify(!Library.edit(path).edited)
        wait(1200)
    }

    function test_holdShowsOriginal() {
        const host = makeHost()
        const ed = openEditor(host, 55)
        ed.setValue("ex", 60)
        const hold = findChild(ed, "editHold")
        const p = hold.mapToItem(host, hold.width / 2, hold.height / 2)
        mousePress(host, p.x, p.y)
        tryVerify(() => ed.showingOriginal, 2000)
        verify(findChild(ed, "originalBadge").visible)
        tryVerify(() => findChild(ed, "editPreview").source.indexOf("/n/") >= 0, 2000)
        mouseRelease(host, p.x, p.y)
        verify(!ed.showingOriginal)
        verify(!findChild(ed, "originalBadge").visible)
        tryVerify(() => findChild(ed, "editPreview").source.indexOf("aex+60") >= 0, 2000)
        ed.setValue("ex", 0)
        tap(host, findChild(ed, "editCancel"))
        tryVerify(() => !ed.active, 2000)
        wait(1200)
    }

    function test_cropHandleDragResizesCrop() {
        const host = makeHost()
        openViewerAt(host, 51)
        tap(host, findChild(host.viewer, "viewerEdit"))
        const ed = findChild(host.viewer, "photoEditor")
        tryVerify(() => ed.active, 2000)
        wait(400)
        tap(host, findChild(ed, "editTab2"))
        wait(100)
        const handle = findChild(ed, "cropHandle3")      // bottom right
        const p = handle.mapToItem(host, handle.width / 2, handle.height / 2)
        drag(host, p.x, p.y, p.x - 80, p.y - 60, 5)
        verify(ed.cw < 0.95 && ed.ch < 0.95, "crop shrank: " + ed.cw + " x " + ed.ch)
        compare(ed.cx, 0)
        compare(ed.cy, 0)
        tap(host, findChild(ed, "editCancel"))
        const sheet = findChild(ed, "discardSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(400)
        tap(host, findChild(sheet, "action0"))
        tryVerify(() => !ed.active, 2000)
        wait(1500)
    }

    function test_deletedPhotoCanBeRecovered() {
        const h = createTemporaryObject(albumsComp, tc)
        wait(250)
        tap(h, findChild(h, "deletedRow"))
        tryCompare(h.stack, "depth", 2, 3000)
        tryCompare(h.stack, "progress", 1, 3000)
        const page = h.stack.currentPage
        const grid = findChild(page, "collectionGrid")
        compare(grid.count, 4)
        tap(h, findChild(page, "selectButton"))
        verify(page.selecting)
        tap(h, findChild(grid, "cell0"))
        tryVerify(() => findChild(page, "selectionBar").y < tc.height - 40, 2000)
        tap(h, findChild(page, "barRecover"))
        compare(Library.deletedCount, 3)
        compare(Library.count, 221)
        tryCompare(grid, "count", 3, 2000)
    }
}
