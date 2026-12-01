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
        grid.positionViewAtIndex(index, GridView.Beginning)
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
        compare(grid.columns, 4)
        // The timeline starts at the newest photos, so the first cells are far down.
        tryVerify(() => grid.contentY > 1000, 2000)
        verify(findChild(host, "levelControl"))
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
    function pinchTouch(item, cx, cy, d0, d1, steps) {
        const te = touchEvent(item)
        te.press(0, item, cx - d0 / 2, cy).press(1, item, cx + d0 / 2, cy).commit()
        for (let i = 1; i <= steps; ++i) {
            const d = d0 + (d1 - d0) * i / steps
            te.move(0, item, cx - d / 2, cy).move(1, item, cx + d / 2, cy).commit()
        }
        te.release(0, item, cx - d1 / 2, cy).release(1, item, cx + d1 / 2, cy).commit()
    }

    function test_pinchChangesTimelineLevel() {
        const host = makeHost()
        const page = findChild(host, "libraryPage")
        compare(page.level, 2)
        pinchTouch(host, 196, 400, 160, 40, 8)       // pinch in: zoom out to months
        tryCompare(page, "level", 1, 3000)
        wait(1200)
        pinchTouch(host, 196, 300, 60, 330, 16)      // spread: back into the grid
        tryCompare(page, "level", 2, 3000)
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

    Component { id: mainComp; Main { } }
    function test_tabsSwitchAndRetapReturnsToRoot() {
        const w = createTemporaryObject(mainComp, tc)
        verify(w)
        wait(300)
        compare(w.tab, 0)
        const content = w.contentRoot
        tap(content, tabItem(content, 1))
        compare(w.tab, 1)
        const loader = findChild(content, "albumsLoader")
        tryVerify(() => loader.item !== null, 3000)
        const stack = findChild(content, "albumsStack")
        verify(stack)
        tryCompare(stack, "depth", 1)
        tap(content, findChild(content, "albumCard1"))
        tryCompare(stack, "depth", 2, 3000)
        tryCompare(stack, "progress", 1, 3000)
        // the tab bar slides away on detail pages
        tryVerify(() => w.tabsGone, 2000)
        w.tab = 0
        compare(findChild(content, "libraryStack").visible, true)
        compare(loader.visible, false)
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
        tap(host, findChild(ed, "editRotate"))
        compare(ed.rot, 3)
        tap(host, findChild(ed, "editEnhance"))
        verify(ed.enhance)
        // narrow the crop: aspect chip Square
        tap(host, findChild(ed, "aspect_Square"))
        verify(ed.cw < 1 || ed.ch < 1)
        verify(Math.abs(ed.cw * ed.rw - ed.ch * ed.rh) < 1)
        tap(host, findChild(ed, "editDone"))
        tryVerify(() => !ed.active, 2000)
        const e = Library.edit(path)
        compare(e.rotation, 3)
        verify(e.enhance)
        verify(e.edited)
        // thumbnails follow: the cell's photo is now square-ish in the model
        compare(grid.model.get(50, "edited"), true)
        // Revert
        tap(host, findChild(v, "viewerEdit"))
        tryVerify(() => ed.active, 2000)
        wait(300)
        tap(host, findChild(ed, "editRevert"))
        tap(host, findChild(ed, "editDone"))
        tryVerify(() => !ed.active, 2000)
        verify(!Library.edit(path).edited)
        wait(1500)
    }

    function test_cropHandleDragResizesCrop() {
        const host = makeHost()
        openViewerAt(host, 51)
        tap(host, findChild(host.viewer, "viewerEdit"))
        const ed = findChild(host.viewer, "photoEditor")
        tryVerify(() => ed.active, 2000)
        wait(400)
        const handle = findChild(ed, "cropHandle3")      // bottom right
        const p = handle.mapToItem(host, handle.width / 2, handle.height / 2)
        drag(host, p.x, p.y, p.x - 80, p.y - 60, 5)
        verify(ed.cw < 0.95 && ed.ch < 0.95, "crop shrank: " + ed.cw + " x " + ed.ch)
        compare(ed.cx, 0)
        compare(ed.cy, 0)
        tap(host, findChild(ed, "editCancel"))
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
