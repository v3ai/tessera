// HomeScreen - paged icon grid, dock, folders, edit mode, widgets, Today page and App Library.
//
// Pager: one spring `pos` in pages (-1 = Today, 0..n-1 = home pages, n = App Library). A finger
// drags it 1:1 (rubber-banded at the ends); on release it springs to the page the flick
// projects to. All input of the page area is handled by the touch handlers of `stage` (hit
// tested against the items' actual geometry), so any gesture can interrupt any animation.
import QtQuick
import QtQml
import QtQuick.Effects
import Tessera.Core
import Tessera.Widgets as W
import Tessera.AppLibrary
import "HomeLayout.js" as L

Item {
    id: root

    // Emitted after an app launch was requested (for tests).
    signal launchRequested(string appId)

    // ---------------------------------------------------------------- public API
    // Scene rect of appId's icon if it is on the current page, in the dock, or in the open folder,
    // else an empty rect. The app close zoom targets it via Registry.object("homescreen").iconRect().
    function iconRect(appId) {
        // Today and the App Library show no home icons: the caller falls back to its own rect.
        if (pos.value < -0.5 || pos.value > pageCount - 0.5) return Qt.rect(0, 0, 0, 0)
        const key = "app:" + appId
        let d = delegateOf(key)
        if (d && d.visible && ((d.isDock && dockOpacity > 0.5) || (!d.isDock && d.page === Math.round(pos.value))))
            return d.iconBox.mapToItem(null, 0, 0, d.iconBox.width, d.iconBox.height)
        const f = store.find(key)
        if (f && f.where === "folder") {
            const fid = store.layout.pages[f.page][f.index].id
            if (folderView.active && folderView.folderId === fid) {
                const r = folderView.iconRectOf(appId)
                if (r.width > 0) return r
            }
            d = delegateOf(fid)
            if (d && d.visible && d.page === Math.round(pos.value))
                return d.iconBox.mapToItem(null, 0, 0, d.iconBox.width, d.iconBox.height)
        }
        return Qt.rect(0, 0, 0, 0)
    }
    // Put an app that was removed from the Home Screen (or never placed) back, on `page` (default: the
    // current page). Returns false if the app is not installed.
    function addApp(appId, page) {
        const p = page === undefined ? Motion.clamp(Math.round(pos.value), 0, store.pageCount - 1) : page
        return store.unhide(appId, p)
    }
    function addWidget(widget, size) { store.addWidget(widget, size, Math.max(0, Math.min(store.pageCount - 1, Math.round(pos.value)))) }
    readonly property alias layoutModel: store
    readonly property real pagePosition: pos.value          // fractional page (-1 Today ... n App Library)
    readonly property int currentPage: targetPage
    // Notification store providing `badges` ({appId: n}); found through the Registry, absent = no badges.
    property var notificationStore: Registry.object("NotificationStore")

    Component.onCompleted: {
        Registry.registerObject("homescreen", root)
        pos.snapTo(ShellState.appLibraryOpen ? store.pageCount : Math.min(ShellState.homePage, store.pageCount - 1))
        targetPage = Math.round(pos.value)
        syncKeys()
    }
    Component.onDestruction: {
        if (Registry.object("homescreen") === root)
            Registry.unregisterObject("homescreen")
    }

    // ---------------------------------------------------------------- geometry
    readonly property real iconSize: Theme.iconSize.app
    readonly property real gridX0: Theme.spacing.xl
    readonly property real cellW: (width - 2 * gridX0) / Theme.grid.columns
    // Local layout tokens (a core-request asks for Theme.grid equivalents), all derived from Theme.
    readonly property real rowH: iconSize + Theme.spacing.xxxl + Theme.spacing.xxs
    readonly property real gridY0: Theme.safeArea.top + Theme.spacing.xxxl
    readonly property int dockSlots: Theme.grid.dockSlots
    readonly property real dockH: iconSize + Theme.spacing.xxl + Theme.spacing.xs
    readonly property real dockInset: Theme.spacing.s
    readonly property real dockTop: height - dockInset - dockH
    readonly property real widgetGap: Theme.spacing.l                  // same as Tessera.Widgets' WidgetFrame
    readonly property real edgeZone: cellW * 0.45                      // drag-to-flip zone at the screen edges
    readonly property real editBarY: Theme.safeArea.top - Theme.spacing.xs
    readonly property real editBarH: Theme.spacing.xxxl - Theme.spacing.xs
    // Widget frames use square cells (cellW) like WidgetFrame; they sit at the top of their row span.
    function widgetWidth(w) { return w * cellW - widgetGap }
    function widgetHeight(h) { return h * cellW - widgetGap }
    readonly property real dockIconY: dockTop + (dockH - iconSize) / 2
    readonly property real dockX0: gridX0
    readonly property real pagerOffset: pos.value * width
    readonly property real pillY: dockTop - Theme.spacing.m - pill.height
    readonly property real dotsY: ShellState.editMode ? pillY + Theme.spacing.m : pillY - Theme.spacing.xxl
    // Integer span of pages the pager currently shows (grid items off this span are culled).
    readonly property int pageLo: Math.floor(pos.value + 1e-6)
    readonly property int pageHi: Math.ceil(pos.value - 1e-6)
    readonly property alias pageLayer: pageLayerItem
    readonly property alias dockLayer: dockLayerItem
    readonly property bool editing: ShellState.editMode

    // ---------------------------------------------------------------- layout
    HomeLayoutModel { id: store }

    property var dragLayout: null
    readonly property var viewLayout: dragLayout ? dragLayout : store.layout
    readonly property var slotList: L.slots(viewLayout)
    readonly property var slotMap: { const m = {}; for (const s of slotList) m[s.key] = s; return m }
    readonly property int pageCount: viewLayout.pages.length
    onSlotListChanged: syncKeys()

    ListModel { id: keys }
    function syncKeys() {
        const want = {}
        for (const s of slotList) want[s.key] = true
        const have = {}
        for (let i = keys.count - 1; i >= 0; --i) {
            const k = keys.get(i).key
            if (!want[k]) keys.remove(i)
            else have[k] = true
        }
        for (const s of slotList)
            if (!have[s.key]) keys.append({ key: s.key })
    }
    function delegateOf(key) {
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (d && d.key === key) return d
        }
        return null
    }
    function badgeFor(appId) {
        const s = notificationStore
        if (!LiveSettings.homeBadges) return 0   // Settings > Home Screen > Show Badges
        return s && s.badges ? (s.badges[appId] || 0) : 0
    }
    Connections {
        target: Registry
        function onObjectRegistered(name, object) { if (name === "NotificationStore") root.notificationStore = object }
    }

    // ---------------------------------------------------------------- pager
    // Crisper than Motion.smooth (0.5 s): the page snaps in about a third of a second, without overshoot.
    readonly property var pagerSpring: ({ response: 0.36, dampingFraction: 1.0 })
    SpringValue { id: pos; preset: root.pagerSpring }
    // True while the pager is visibly travelling (not just in the spring's last sub-pixel tail).
    readonly property bool pagerMoving: pos.running && (Math.abs(pos.value - pos.target) > 0.01 || Math.abs(pos.velocity) > 0.05)
    readonly property bool pageAnimating: pos.running
    property int targetPage: 0
    function minPage() { return editing ? 0 : -1 }
    function maxPage() { return editing ? pageCount - 1 : pageCount }
    function goToPage(p) {
        p = Motion.clamp(p, minPage(), maxPage())
        targetPage = p
        const home = Motion.clamp(p, 0, store.pageCount - 1)
        if (ShellState.homePage !== home) ShellState.homePage = home
        const lib = p === pageCount && !editing
        if (ShellState.appLibraryOpen !== lib) ShellState.appLibraryOpen = lib
        if (ShellState.reduceMotion) pos.snapTo(p)
        else pos.animateTo(p)
    }
    function dismissTransient() {
        menu.open = false
        pickerOpen = false
        confirm.open = false
    }
    function settleNearest() { goToPage(Math.round(pos.value)) }
    Connections {
        target: ShellState
        function onHomePageChanged() {
            if (!ShellState.appLibraryOpen && ShellState.homePage !== Motion.clamp(root.targetPage, 0, root.pageCount - 1))
                root.goToPage(ShellState.homePage)
        }
        function onAppLibraryOpenChanged() {
            if (ShellState.appLibraryOpen && root.targetPage !== root.pageCount) root.goToPage(root.pageCount)
            else if (!ShellState.appLibraryOpen && root.targetPage === root.pageCount && !root.editing)
                root.goToPage(Motion.clamp(ShellState.homePage, 0, root.pageCount - 1))
        }
        function onEditModeChanged() {
            if (!ShellState.editMode) {
                root.cancelDrag()
                menu.open = false
                root.pickerOpen = false
                if (root.dragLayout === null) store.tidy()
                if (root.targetPage > root.pageCount - 1 && !ShellState.appLibraryOpen) root.goToPage(root.pageCount - 1)
            } else {
                menu.open = false
                if (root.targetPage < 0 || root.targetPage >= root.pageCount) root.goToPage(Motion.clamp(root.targetPage, 0, root.pageCount - 1))
            }
        }
        // anything that takes over the screen dismisses transient sheets
        function onAppVisibleChanged() { root.dismissTransient() }
        function onLockedChanged() { root.dismissTransient() }
        function onCcOpenChanged() { root.dismissTransient() }
        function onNcOpenChanged() { root.dismissTransient() }
        function onSwitcherOpenChanged() { root.dismissTransient() }
        function onSearchOpenChanged() { root.dismissTransient() }
        function onFolderOpenChanged() {
            if (ShellState.folderOpen && !folderView.open) {
                // asked from outside: open the first folder, if there is one
                const f = root.firstFolderKey()
                if (f !== "") root.openFolder(f)
                else ShellState.folderOpen = false
            } else if (!ShellState.folderOpen && folderView.open) {
                root.closeFolder()
            }
        }
    }
    onPageCountChanged: {
        if (ShellState.appLibraryOpen) { if (targetPage !== pageCount) goToPage(pageCount) }
        else if (targetPage > maxPage()) goToPage(maxPage())
    }


    // Dock, dots and pill fade out towards the App Library and towards Today.
    readonly property real dockOpacity: (1 - Motion.clamp(pos.value - (pageCount - 1), 0, 1)) * (1 - Motion.clamp(-pos.value, 0, 1))
    property string pressKey: ""      // item key (or "pill") under the finger, for press feedback
    property string folderKey: ""     // open folder item id ("" = none)
    property var folderApps: []
    property string folderName: ""
    property rect folderOrigin: Qt.rect(0, 0, 0, 0)
    property bool pickerOpen: false
    readonly property bool overlayUp: menu.open || folderView.open || folderView.dragOutActive || confirm.open || pickerOpen

    // ---------------------------------------------------------------- content (blurred behind overlays)
    Item {
        id: stage
        objectName: "homeStage"
        anchors.fill: parent
        readonly property real focusProgress: Math.max(menu.shown, folderView.shown)
        layer.enabled: focusProgress > 0.01 && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: stage.focusProgress
            blurMax: 28
            brightness: -0.08 * stage.focusProgress
        }

        Material {
            id: platter
            objectName: "dock"
            x: 12
            y: root.dockTop
            width: root.width - 24
            height: root.dockH
            kind: "dock"
            source: Backdrops.wallpaper
            radius: Theme.radius.dock
            opacity: root.dockOpacity
            visible: opacity > 0.01
        }

        TodayPage {
            id: today
            objectName: "todayPage"
            home: root
            x: (-1 - pos.value) * root.width
            width: root.width
            height: root.height
            visible: pos.value < -0.001
        }
        AppLibrary {
            id: library
            objectName: "appLibraryPage"
            x: (root.pageCount - pos.value) * root.width
            width: root.width
            height: root.height
            visible: pos.value > root.pageCount - 1 + 0.001
            onLaunchRequested: (appId) => root.launchRequested(appId)
        }

        Item { id: dockLayerItem; objectName: "dockLayer"; anchors.fill: parent; z: 1 }
        // All grid items live here, so paging moves one node instead of rewriting every item's x.
        Item { id: pageLayerItem; objectName: "pageLayer"; width: parent.width; height: parent.height; x: -root.pagerOffset; z: 2 }

        // Not a Repeater: delegates are parented to the page or dock layer by HomeItem itself.
        Instantiator {
            id: items
            model: keys
            delegate: HomeItem { home: root }
        }

        PageDots {
            id: dots
            objectName: "pageDots"
            count: root.pageCount
            position: Motion.clamp(pos.value, 0, root.pageCount - 1)
            x: (root.width - width) / 2
            y: root.dotsY
            opacity: root.dockOpacity
            Behavior on y { SpringBehavior { preset: Motion.standard } }
        }
        SearchPill {
            id: pill
            objectName: "searchPill"
            x: (root.width - width) / 2
            y: root.pillY
            opacity: root.editing ? 0 : root.dockOpacity
            visible: opacity > 0.01
            pressed: root.pressKey === "pill"
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }

        // Edit mode controls: add widget (left), Done (right).
        Item {
            id: editBar
            objectName: "editBar"
            width: root.width
            height: root.editBarH
            y: root.editBarY
            opacity: root.editing ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            Item {
                id: plusButton
                objectName: "addWidgetButton"
                x: Theme.margin
                width: 44
                height: parent.height
                scale: root.pressKey === "plus" ? 0.94 : 1
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
                Icon { anchors.centerIn: parent; name: "list-add-symbolic"; size: 16; color: Theme.onWallpaper }
            }
            Item {
                id: doneButton
                objectName: "doneButton"
                x: root.width - Theme.margin - width
                width: 64
                height: parent.height
                scale: root.pressKey === "done" ? 0.94 : 1
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
                ShellText { anchors.centerIn: parent; text: qsTr("Done"); font: Theme.headline; color: Theme.onWallpaper }
            }
        }

        // ------------------------------------------------------------ input
        property bool ignorePress: false
        property bool caught: false
        property bool moved: false
        property string armedKey: ""
        property string dragMode: ""      // "", "pager", "search", "item", "scrub"
        property real pageStart: 0
        property real lastMoveMs: 0
        property real lastTy: 0
        property real searchV: 0
        property bool pastDetent: false
        property int scrubPage: -99

        function rectOf(item) { return Qt.rect(item.x, item.y, item.width, item.height) }
        function inRect(p, r, grow) {
            const g = grow || 0
            return p.x >= r.x - g && p.x <= r.x + r.width + g && p.y >= r.y - g && p.y <= r.y + r.height + g
        }
        function regionAt(p) {   // chrome regions: "done", "plus", "pill", "dots" or ""
            if (root.editing) {
                if (root.minusAt(p) !== "") return ""      // a remove badge wins over the chrome above it
                if (inRect(p, Qt.rect(doneButton.x, editBar.y, doneButton.width, editBar.height), 4)) return "done"
                if (inRect(p, Qt.rect(plusButton.x, editBar.y, plusButton.width, editBar.height), 4)) return "plus"
            }
            if (root.dockOpacity > 0.5) {
                if (!root.editing && inRect(p, Qt.rect(pill.x, pill.y, pill.width, pill.height), 10)) return "pill"
                if (inRect(p, Qt.rect(dots.x, dots.y, dots.width, dots.height), 16)) return "dots"
            }
            return ""
        }

        TapHandler {
            id: tapH
            longPressThreshold: 0.5
            onPressedChanged: {
                if (pressed) {
                    stage.ignorePress = root.overlayUp
                    stage.caught = false
                    stage.moved = false
                    stage.armedKey = ""
                    if (stage.ignorePress) return
                    if (root.pagerMoving) {    // catch a page that is still moving
                        pos.stop()
                        stage.caught = true
                    }
                    const r = stage.regionAt(point.position)
                    root.pressKey = r !== "" && r !== "dots" ? r : (r === "" ? root.hit(point.position) : "")
                } else {
                    root.pressKey = ""
                    stage.armedKey = ""
                    if (stage.caught && stage.dragMode === "") root.settleNearest()
                }
            }
            onTapped: (point) => {
                if (stage.ignorePress) return
                if (stage.caught) { stage.caught = false; root.settleNearest(); return }
                root.handleTap(point.position)
            }
            onLongPressed: {
                if (stage.ignorePress || stage.caught) return
                root.handleLongPress(point.position)
            }
        }
        DragHandler {
            id: dragH
            target: null
            onActiveChanged: {
                if (active) stage.dragBegan(centroid.pressPosition, centroid.position)
                else stage.dragEnded()
            }
            onTranslationChanged: if (active) stage.dragMoved(translation, centroid.position)
        }

        function dragBegan(press, cur) {
            dragMode = ""
            if (ignorePress) return
            root.pressKey = ""
            const key = root.hit(press)
            if (menu.open) {
                if (armedKey !== "" && key === armedKey) {
                    ShellState.editMode = true
                    menu.open = false
                    dragMode = "item"
                    root.beginDrag(key, cur)
                }
                return
            }
            if (root.editing && key !== "") {
                dragMode = "item"
                root.beginDrag(key, cur)
                return
            }
            if (regionAt(press) === "dots") {
                dragMode = "scrub"
                scrubPage = -99
                moved = true
                dragMoved(Qt.point(0, 0), cur)
                return
            }
            const dx = cur.x - press.x, dy = cur.y - press.y
            if (Math.abs(dx) >= Math.abs(dy)) {
                dragMode = "pager"
                pageStart = pos.value
                pos.stop()
                lastMoveMs = Date.now()
            } else if (dy > 0 && !root.editing && !ShellState.searchOpen && ShellState.searchProgress === 0
                       && pos.value > -0.5 && pos.value < root.pageCount - 0.5) {
                dragMode = "search"
                lastTy = 0
                searchV = 0
                pastDetent = false
                lastMoveMs = Date.now()
            }
        }
        function dragMoved(tr, cur) {
            if (dragMode === "pager") {
                let raw = pageStart - tr.x / root.width
                const lo = root.minPage(), hi = root.maxPage()
                if (raw < lo) raw = lo - Motion.rubberBand((lo - raw) * root.width, root.width) / root.width
                else if (raw > hi) raw = hi + Motion.rubberBand((raw - hi) * root.width, root.width) / root.width
                pos.snapTo(raw)
                lastMoveMs = Date.now()
            } else if (dragMode === "search") {
                const p = Motion.clamp(tr.y / root.searchTravel, 0, 1)
                const now = Date.now()
                if (now > lastMoveMs) searchV = 0.6 * searchV + 0.4 * ((tr.y - lastTy) / root.searchTravel) / ((now - lastMoveMs) / 1000)
                lastTy = tr.y
                lastMoveMs = now
                ShellState.searchProgress = p
                const past = p > 0.5
                if (past !== pastDetent) { pastDetent = past; Haptics.selection() }
            } else if (dragMode === "item") {
                root.updateDrag(Qt.point(cur.x, cur.y))
            } else if (dragMode === "scrub") {
                const page = dots.indexAt(cur.x - dots.x)
                if (page !== scrubPage) {
                    if (scrubPage !== -99) Haptics.selection()
                    scrubPage = page
                    root.goToPage(page)
                }
            }
        }
        function dragEnded() {
            const mode = dragMode
            dragMode = ""
            if (mode === "pager") {
                const v = Date.now() - lastMoveMs > 90 ? 0 : pos.velocity
                const base = Math.round(pageStart)
                const t = Motion.clamp(Math.round(Motion.project(pos.value, v)), base - 1, base + 1)
                root.goToPage(t)
            } else if (mode === "search") {
                const v = Date.now() - lastMoveMs > 90 ? 0 : searchV
                const p = ShellState.searchProgress
                const open = p > 0.2 && Motion.project(p, v, 0.99) > 0.5
                ShellState.searchOpen = open
                ShellState.searchProgress = 0
            } else if (mode === "item") {
                root.endItemDrag()
            }
            if (caught && mode === "") root.settleNearest()
        }
    }

    readonly property real searchTravel: 260
    property alias dotsItem: dots

    // ---------------------------------------------------------------- hit testing and taps
    // Key of the item under p (scene coordinates), "" if none.
    function hit(p) {
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (!d || !d.visible || d.kind === "" || d.dragging) continue
            if (d.isDock && dockOpacity < 0.5) continue
            let h = d.kind === "widget" ? d.height : (d.isDock ? dockH : iconSize + 24)
            let y0 = d.kind === "widget" || !d.isDock ? d.y : dockTop
            const x0 = d.sceneX()
            if (p.x >= x0 && p.x <= x0 + d.width && p.y >= y0 && p.y <= y0 + h)
                return d.key
        }
        return ""
    }
    // Key of the item whose remove badge is under p (edit mode), "".
    function minusAt(p) {
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (!d || !d.visible || d.kind === "" || d.dragging) continue
            if (d.isDock ? dockOpacity < 0.5 : d.page !== Math.round(pos.value)) continue
            const m = d.mapFromItem(root, p.x, p.y)
            const mr = d.minusRect
            if (m.x >= mr.x && m.x <= mr.x + mr.width && m.y >= mr.y && m.y <= mr.y + mr.height) return d.key
        }
        return ""
    }
    function handleTap(p) {
        if (editing) {
            const mk = minusAt(p)
            if (mk !== "") { requestRemove(mk); return }
        }
        const r = stage.regionAt(p)
        if (r === "done") { Haptics.selection(); ShellState.editMode = false; return }
        if (r === "plus") { pickerOpen = true; return }
        if (r === "pill") { ShellState.searchOpen = true; return }
        if (r === "dots") {
            goToPage(dots.indexAt(p.x - dots.x))
            Haptics.selection()
            return
        }
        const key = hit(p)
        if (key === "") {
            if (editing) ShellState.editMode = false      // tap on empty wallpaper leaves edit mode
            return
        }
        const d = delegateOf(key)
        if (!d) return
        if (editing) {
            if (d.kind === "folder") openFolder(key)
            return
        }
        if (d.kind === "app") launch(d.appId, d.iconBox.mapToItem(null, 0, 0, d.iconBox.width, d.iconBox.height))
        else if (d.kind === "folder") openFolder(key)
    }
    function launch(appId, rect) {
        ShellState.launchOrigin = rect
        ShellState.launchingAppId = appId
        launchRequested(appId)
        AppModel.launch(appId)
    }

    // ---------------------------------------------------------------- long press menu
    property string menuKey: ""
    function handleLongPress(p) {
        if (editing || overlayUp) return
        const key = hit(p)
        if (key === "") return
        const d = delegateOf(key)
        if (!d) return
        menuKey = key
        stage.armedKey = key
        pressKey = ""
        menu.isWidget = d.kind === "widget"
        menu.appId = d.kind === "app" ? d.appId : ""
        menu.folderApps = d.kind === "folder" ? d.itemData.apps : []
        menu.itemRect = d.kind === "widget" ? d.mapToItem(root, 0, 0, d.width, d.height)
                                            : d.iconBox.mapToItem(root, 0, 0, d.iconBox.width, d.iconBox.height)
        menu.actions = [
            { id: "edit", label: qsTr("Edit Home Screen"), icon: "document-edit-symbolic" },
            d.kind === "widget" ? { id: "remove", label: qsTr("Remove Widget"), icon: "list-remove-symbolic", destructive: true }
            : d.kind === "folder" ? { id: "remove", label: qsTr("Remove Folder"), icon: "list-remove-symbolic", destructive: true }
            : { id: "remove", label: qsTr("Remove App"), icon: "list-remove-symbolic", destructive: true }
        ]
        Haptics.impact(Haptics.Medium)
        menu.open = true
    }
    ContextMenu {
        id: menu
        objectName: "contextMenu"
        z: 10
        anchors.fill: parent
        onDismissed: open = false
        onTriggered: (id) => {
            open = false
            if (id === "edit") ShellState.editMode = true
            else if (id === "remove") root.requestRemove(root.menuKey)
        }
    }

    // ---------------------------------------------------------------- remove
    property string removeKey: ""
    function requestRemove(key) {
        const it = store.item(key)
        if (!it) return
        if (it.type === "widget") { store.remove(key); Haptics.impact(Haptics.Light); return }
        removeKey = key
        if (it.type === "app") {
            confirm.title = qsTr("Remove “%1”?").arg(AppModel.app(it.appId).name)
            confirm.message = qsTr("It stays installed and remains in the App Library.")
            confirm.confirmText = qsTr("Remove from Home Screen")
        } else {
            confirm.title = qsTr("Remove folder “%1”?").arg(it.name)
            confirm.message = qsTr("Its apps move to the end of your pages.")
            confirm.confirmText = qsTr("Remove Folder")
        }
        confirm.open = true
    }
    ConfirmDialog {
        id: confirm
        objectName: "removeConfirm"
        z: 30
        anchors.fill: parent
        onConfirmed: {
            if (root.removeKey !== "") {
                if (folderView.open && root.removeKey.indexOf("app:") === 0 && store.find(root.removeKey) && store.find(root.removeKey).where === "folder") {
                    store.remove(root.removeKey)
                    root.refreshFolder()
                } else {
                    store.remove(root.removeKey)
                }
                Haptics.notification(Haptics.Success)
            }
            root.removeKey = ""
        }
        onCanceled: root.removeKey = ""
    }

    // ---------------------------------------------------------------- folders
    function firstFolderKey() {
        for (const s of slotList) if (s.item.type === "folder" && !s.dock) return s.key
        return ""
    }
    function refreshFolder() {
        if (folderKey === "") return
        const it = store.item(folderKey)
        if (!it || it.type !== "folder") { closeFolder(); return }
        folderApps = it.apps
        folderName = it.name
    }
    function openFolder(key) {
        const d = delegateOf(key)
        if (!d) return
        folderKey = key
        folderOrigin = d.iconBox.mapToItem(root, 0, 0, d.iconBox.width, d.iconBox.height)
        refreshFolder()
        ShellState.folderOpen = true
        Haptics.impact(Haptics.Light)
    }
    function closeFolder() {
        folderKey = ""
        if (ShellState.folderOpen) ShellState.folderOpen = false
    }
    Connections {
        target: store
        function onCommitted() { root.refreshFolder() }
    }
    FolderView {
        id: folderView
        objectName: "folderView"
        z: 20
        anchors.fill: parent
        home: root
        folderId: root.folderKey
        name: root.folderName
        apps: root.folderApps
        originRect: root.folderOrigin
        open: root.folderKey !== ""
        onCloseRequested: root.closeFolder()
        onRenamed: (n) => store.renameFolder(root.folderKey, n)
        onReordered: (appId, index) => store.reorderInFolder(root.folderKey, appId, index)
        onRemoveRequested: (appId) => root.requestRemove("app:" + appId)
        onLaunchRequested: (appId, origin) => {
            root.closeFolder()
            root.launch(appId, origin)
        }
    }

    // ---------------------------------------------------------------- widget picker
    W.WidgetGallery {
        id: picker
        objectName: "widgetPicker"
        z: 40
        anchors.fill: parent
        onOpenChanged: root.pickerOpen = open
        onAddRequested: (widget, size) => root.addWidget(widget, size)
    }
    Binding { target: picker; property: "open"; value: root.pickerOpen }

    // ---------------------------------------------------------------- dragging items (edit mode)
    property string dragKey: ""
    property point dragOrigin: Qt.point(0, 0)
    property point grabOffset: Qt.point(0, 0)
    property string mergeTarget: ""
    property int _srcPage: -1
    property var _finger: Qt.point(0, 0)
    property string _pendingKey: ""
    property var _pending: null
    property string _appliedKey: ""
    property int _edgeWant: 0

    function beginDrag(key, finger) {
        const d = delegateOf(key)
        if (!d) return
        dragLayout = store.layout
        const f = L.find(dragLayout, key)
        _srcPage = f && f.where !== "dock" ? f.page : -1
        grabOffset = Qt.point(finger.x - d.x, finger.y - d.y)
        dragOrigin = Qt.point(d.x, d.y)
        mergeTarget = ""
        _pendingKey = ""
        _appliedKey = ""
        dragKey = key
        Haptics.impact(Haptics.Light)
        updateDrag(finger)
    }
    // An app dragged out of an open folder continues as a drag on the home grid.
    function beginDragOut(appId, finger, grab) {
        const key = "app:" + appId
        const page = Motion.clamp(targetPage, 0, store.pageCount - 1)
        dragLayout = L.move(store.layout, key, page, 9999, -1)
        _srcPage = -1
        grabOffset = grab
        mergeTarget = ""
        _pendingKey = ""
        _appliedKey = ""
        dragKey = key
        dragOrigin = Qt.point(finger.x - grab.x, finger.y - grab.y)
        Haptics.impact(Haptics.Light)
        updateDrag(finger)
    }
    function updateDrag(finger) {
        if (dragKey === "") return
        _finger = finger
        dragOrigin = Qt.point(finger.x - grabOffset.x, finger.y - grabOffset.y)
        const want = finger.x < edgeZone ? -1 : (finger.x > width - edgeZone ? 1 : 0)
        if (want !== _edgeWant) {
            _edgeWant = want
            edgeTimer.stop()
            if (want !== 0) edgeTimer.restart()
        }
        computeCandidate(finger)
    }
    function computeCandidate(finger) {
        const dragged = L.itemById(dragLayout, dragKey)
        if (!dragged) return
        // the dock
        if (dragged.type === "app" && finger.y > dockTop - 6) {
            const others = dragLayout.dock.filter(i => i.id !== dragKey)
            if (others.length < L.DOCK_MAX) {
                const n = others.length + 1
                const x0 = dockX0 + (dockSlots - n) * cellW / 2
                setCandidate({ kind: "dock", index: Motion.clamp(Math.floor((finger.x - x0) / cellW), 0, n - 1) })
                return
            }
        }
        const page = Motion.clamp(targetPage, 0, dragLayout.pages.length)
        const px = finger.x - (page - pos.value) * width - gridX0
        const py = finger.y - gridY0
        const rest = (dragLayout.pages[page] || []).filter(i => i.id !== dragKey)
        const res = L.pack(rest)
        if (dragged.type === "app") {
            const shown = L.pack(dragLayout.pages[page] || [])
            for (const s of shown.slots) {
                if (s.item.id === dragKey || s.w !== 1 || s.h !== 1 || (s.item.type !== "app" && s.item.type !== "folder")) continue
                if (s.item.type === "folder" && s.item.apps.length >= L.FOLDER_MAX) continue
                const cx = (s.col + 0.5) * cellW, cy = s.row * rowH + iconSize / 2
                if (Math.hypot(px - cx, py - cy) < iconSize * 0.42) {
                    setCandidate({ kind: "merge", target: s.item.id })
                    return
                }
            }
        }
        // below/after the last item: append
        const hc = Math.floor(px / cellW), hr = Math.floor(py / rowH)
        let lastRow = -1, lastCol = -1
        for (const s of res.slots) {
            const er = s.row + s.h - 1
            if (er > lastRow || (er === lastRow && s.col + s.w - 1 > lastCol)) { lastRow = er; lastCol = s.col + s.w - 1 }
        }
        if (hr > lastRow || (hr === lastRow && hc > lastCol)) {
            setCandidate({ kind: "move", page: page, index: rest.length })
            return
        }
        let best = 0, bestD = 1e9
        for (let i = 0; i <= rest.length; ++i) {
            const arr = rest.slice()
            arr.splice(i, 0, dragged)
            const r = L.pack(arr)
            for (const s of r.slots) {
                if (s.item.id !== dragKey) continue
                const dd = Math.hypot(px - (s.col + s.w / 2) * cellW, py - (s.row * rowH + (s.h === 1 ? iconSize / 2 : s.h * rowH / 2)))
                if (dd < bestD) { bestD = dd; best = i }
            }
        }
        setCandidate({ kind: "move", page: page, index: best })
    }
    function setCandidate(c) {
        const k = c.kind + ":" + (c.page === undefined ? "" : c.page) + ":" + (c.index === undefined ? "" : c.index) + ":" + (c.target || "")
        if (k === _appliedKey) { candTimer.stop(); _pendingKey = ""; return }
        if (k === _pendingKey) return
        _pendingKey = k
        _pending = c
        candTimer.interval = c.kind === "merge" ? 450 : 90
        candTimer.restart()
    }
    function applyCandidate() {
        const c = _pending
        if (!c || dragKey === "") return
        _appliedKey = _pendingKey
        _pendingKey = ""
        if (c.kind === "merge") {
            mergeTarget = c.target
            Haptics.selection()
            return
        }
        mergeTarget = ""
        if (c.kind === "dock") dragLayout = L.moveToDock(dragLayout, dragKey, c.index)
        else dragLayout = L.move(dragLayout, dragKey, c.page, c.index, _srcPage)
    }
    Timer { id: candTimer; onTriggered: root.applyCandidate() }
    Timer {
        id: edgeTimer
        interval: 550
        onTriggered: {
            if (root.dragKey === "" || root._edgeWant === 0) return
            let t = root.targetPage + root._edgeWant
            const last = root.dragLayout.pages.length - 1
            // a new page may be started only from a page that holds more than the dragged item
            if (t > last) {
                const others = (root.dragLayout.pages[last] || []).filter(i => i.id !== root.dragKey)
                if (others.length === 0) return
                t = last + 1
            }
            if (t < 0) return
            root.targetPage = t
            if (ShellState.reduceMotion) pos.snapTo(t)
            else pos.animateTo(t)
            Haptics.selection()
            root._appliedKey = ""
            root.computeCandidate(root._finger)
            edgeTimer.restart()
        }
    }
    function endItemDrag() {
        if (dragKey === "") return
        candTimer.stop()
        edgeTimer.stop()
        _edgeWant = 0
        if (_pendingKey !== "" && _pending && _pending.kind !== "merge") applyCandidate()
        const key = dragKey
        const merge = mergeTarget
        let next = dragLayout
        if (merge !== "") {
            const t = L.itemById(store.layout, merge)
            if (t && t.type === "folder") next = L.addToFolder(store.layout, merge, key)
            else if (t) next = L.createFolder(store.layout, merge, key, L.categoryName(AppModel.app(t.appId).categories))
        } else {
            next = L.normalize(L.clone(dragLayout))
        }
        mergeTarget = ""
        store.commit(next)
        store.reconcile()      // the app list may have changed while the finger was down
        dragKey = ""
        dragLayout = null
        const pg = store.find(key)
        goToPage(pg && pg.where !== "dock" ? pg.page : Motion.clamp(targetPage, 0, store.pageCount - 1))
        Haptics.impact(Haptics.Light)
    }
    function cancelDrag() { if (dragKey !== "") endItemDrag() }
}
