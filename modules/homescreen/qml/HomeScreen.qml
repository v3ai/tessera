// HomeScreen - paged icon grid, dock, folders, edit mode, widgets, Today page and App Library.
//
// Pager: one spring `pos` in pages (-1 = Today, 0..n-1 = home pages, n = App Library). A finger
// drags it 1:1 (rubber-banded at the ends); on release it springs to the page the flick
// projects to. All input of the page area is handled by the touch handlers of `stage` (hit
// tested against the items' actual geometry), so any gesture can interrupt any animation.
//
// Layers (bottom to top): `content` (zooms out on launch / in on unlock) holds `stage` (the
// home content, blurred behind the long-press menu and folders), the peek veil and the lift
// layers (the long-pressed item, drawn sharp above the blur). Menu, folder, dialogs and the
// widget gallery sit above `content`.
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
    // The rect is the icon's resting place (the launch zoom of the home content is not applied).
    function iconRect(appId: var): var {
        // Today and the App Library show no home icons: the caller falls back to its own rect.
        if (pos.value < -0.5 || pos.value > pageCount - 0.5) return Qt.rect(0, 0, 0, 0)
        const key = "app:" + appId
        let d = delegateOf(key)
        if (placedHere(d) && ((d.isDock && dockOpacity > 0.5) || (!d.isDock && d.page === Math.round(pos.value))))
            return restRect(d.iconBox)
        const f = store.find(key)
        if (f && f.where === "folder") {
            const fid = store.layout.pages[f.page][f.index].id
            if (folderView.active && folderView.folderId === fid) {
                const r = folderView.iconRectOf(appId)
                if (r.width > 0) return r
            }
            d = delegateOf(fid)
            if (placedHere(d) && d.page === Math.round(pos.value))
                return restRect(d.iconBox)
        }
        return Qt.rect(0, 0, 0, 0)
    }
    // The item is laid out on the current span of pages or in the dock. Not `visible`: that is
    // false for every item while an app covers the home screen (the content fades out with the
    // launch zoom and stops drawing), which is exactly when the close zoom and the switcher ask.
    function placedHere(d: var): bool {
        return !!d && d.slot !== null && d.onScreen
    }
    // Put an app that was removed from the Home Screen (or never placed) back, on `page` (default: the
    // current page). Returns false if the app is not installed.
    function addApp(appId: var, page: var): var {
        const p = page === undefined ? Motion.clamp(Math.round(pos.value), 0, store.pageCount - 1) : page
        return store.unhide(appId, p)
    }
    function addWidget(widget: var, size: var): void { store.addWidget(widget, size, Math.max(0, Math.min(store.pageCount - 1, Math.round(pos.value)))) }
    // An app dragged in from another surface (the App Library): page to the last home page, enter
    // edit mode and continue as a normal pick-up under the finger (scene point). kind: "app".
    function beginExternalDrag(kind: var, payload: var, scenePoint: var): bool {
        if (kind !== "app" || AppModel.indexOf(payload) < 0) return false
        const p = mapFromItem(null, scenePoint.x, scenePoint.y)
        dismissTransient()
        if (!ShellState.editMode) ShellState.editMode = true
        goToPage(store.pageCount - 1, false)
        const key = "app:" + payload
        const lastPage = store.pageCount - 1
        let base = store.layout
        if (!L.find(base, key)) base = L.unhide(base, payload, lastPage)
        dragLayout = L.move(base, key, lastPage, 9999, -1)
        _srcPage = -1
        grabOffset = Qt.point(cellW / 2, iconSize / 2)
        mergeTarget = ""
        _pendingKey = ""
        _appliedKey = ""
        dragKey = key
        externalDrag = true
        Haptics.impact(Haptics.Light)
        updateDrag(Qt.point(p.x, p.y))
        return true
    }
    // The finger of an external drag moved / lifted (scene coordinates).
    function moveExternalDrag(scenePoint: var): void { if (externalDrag) { const p = mapFromItem(null, scenePoint.x, scenePoint.y); updateDrag(Qt.point(p.x, p.y)) } }
    function endExternalDrag(): void { if (externalDrag) { externalDrag = false; endItemDrag() } }
    property bool externalDrag: false

    readonly property alias layoutModel: store
    readonly property real pagePosition: pos.value          // fractional page (-1 Today ... n App Library)
    readonly property int currentPage: targetPage
    // Notification store providing `badges` ({appId: n}); found through the Registry, absent = no badges.
    property var notificationStore: Registry.object("NotificationStore")

    Component.onCompleted: {
        Registry.registerObject("homescreen", root)
        pos.snapTo(ShellState.appLibraryOpen ? store.pageCount : Math.min(ShellState.homePage, store.pageCount - 1))
        targetPage = Math.round(pos.value)
        unlockSpring.snapTo(ShellState.locked ? Motion.clamp(ShellState.lockProgress, 0, 1) : 1)
        syncKeys()
    }
    Component.onDestruction: {
        if (Registry.object("homescreen") === root)
            Registry.unregisterObject("homescreen")
    }

    // ---------------------------------------------------------------- geometry
    // Home grid (spec 2.2; local tokens until core has Theme.grid.columnPitch/rowPitch/top, see
    // docs/core-requests/homescreen.md): 60 pt icons, 90 pt columns, 98 pt rows, first row at 72.
    readonly property real iconSize: 60
    readonly property real cellW: Theme.grid.columnPitch                // column pitch (slot width): 90, less on narrow screens
    readonly property real rowH: Theme.grid.rowPitch                                     // row pitch
    // Left edge of column 0's slot; the icon is centred in it (icon left edge 31.5 on 393 pt).
    readonly property real gridX0: (width - (Theme.grid.columns - 1) * cellW - iconSize) / 2 - (cellW - iconSize) / 2
    readonly property real gridY0: Theme.grid.top
    readonly property real widgetOverhang: 4
    readonly property real labelMaxWidth: cellW - 10
    readonly property int dockSlots: Theme.grid.dockSlots
    readonly property real dockInset: 12
    readonly property real dockH: 92
    readonly property real dockSide: 12
    readonly property real dockTop: height - dockInset - dockH
    readonly property real dockRadius: Math.max(26, Theme.displayCornerRadius - dockInset)
    readonly property real edgeZone: 24                                 // drag-to-flip zone at the screen edges
    // Edit mode: "+" and "Done" sit in the status band (the status bar steps aside meanwhile), so they
    // never cover the remove badges of the first row (grid from gridY0, badges from y 65).
    readonly property real editBarY: Math.round((Theme.statusBarHeight - editBarH) / 2)
    readonly property real editBarH: 32
    // Widget frames span whole cells: 8 pt wider than the icons they cover, icon top to icon bottom.
    function widgetWidth(w: var): var { return (w - 1) * cellW + iconSize + 2 * widgetOverhang }
    function widgetHeight(h: var): var { return (h - 1) * rowH + iconSize }
    readonly property real dockIconY: dockTop + (dockH - iconSize) / 2
    readonly property real dockX0: gridX0
    // Dock slot x (slot width cellW, icon centred): 4 items on the grid columns, fewer spread evenly.
    function dockSlotX(i: var, n: var): var {
        if (n >= dockSlots) return gridX0 + i * cellW
        const span = width - 2 * dockSide
        return dockSide + span * (i + 0.5) / Math.max(1, n) - cellW / 2
    }
    function dockIndexAt(x: var, n: var): var {
        let best = 0, bestD = 1e9
        for (let i = 0; i < n; ++i) {
            const d = Math.abs(dockSlotX(i, n) + cellW / 2 - x)
            if (d < bestD) { bestD = d; best = i }
        }
        return best
    }
    readonly property real pagerOffset: pos.value * width
    readonly property real pillY: dockTop - 17 - 30
    // Integer span of pages the pager currently shows (grid items off this span are culled).
    readonly property int pageLo: Math.floor(pos.value + 1e-6)
    readonly property int pageHi: Math.ceil(pos.value - 1e-6)
    readonly property alias pageLayer: pageLayerItem
    readonly property alias dockLayer: dockLayerItem
    readonly property alias liftLayer: liftLayerItem
    readonly property alias liftDockLayer: liftDockLayerItem
    readonly property bool editing: ShellState.editMode
    readonly property bool effectsAvailable: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
    readonly property var badgeSpring: ({ response: 0.35, dampingFraction: 0.7 })

    // ---------------------------------------------------------------- layout
    HomeLayoutModel { id: store }

    property var dragLayout: null
    readonly property var viewLayout: dragLayout ? dragLayout : store.layout
    readonly property var slotList: L.slots(viewLayout)
    readonly property var slotMap: { const m = {}; for (const s of slotList) m[s.key] = s; return m }
    readonly property int pageCount: viewLayout.pages.length
    onSlotListChanged: syncKeys()

    ListModel { id: keys }
    function syncKeys(): void {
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
    function delegateOf(key: var): var {
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (d && d.key === key) return d
        }
        return null
    }
    function badgeFor(appId: var): var {
        const s = notificationStore
        if (!LiveSettings.homeBadges) return 0   // Settings > Home Screen > Show Badges
        return s && s.badges ? (s.badges[appId] || 0) : 0
    }
    // A folder's badge is the sum of its apps' badges.
    function folderBadge(apps: var): var {
        let n = 0
        for (const a of apps || []) n += badgeFor(a)
        return n
    }
    Connections {
        target: Registry
        function onObjectRegistered(name, object) { if (name === "NotificationStore") root.notificationStore = object }
    }
    // Resting rect of an item in scene coordinates, without the launch zoom of `content`.
    function restRect(it: var): var {
        const r = it.mapToItem(content, 0, 0, it.width, it.height)
        const p = root.mapToItem(null, r.x, r.y)
        return Qt.rect(p.x, p.y, r.width, r.height)
    }

    // ---------------------------------------------------------------- pager
    // Stiffer than Motion.page (0.35 s, see docs/core-requests/homescreen.md): critically damped, so
    // no overshoot, and the page is at rest about 0.3 s after the release (0.36 s took ~0.38 s).
    readonly property var pagerSpring: ({ response: 0.30, dampingFraction: 1.0 })
    SpringValue { id: pos; preset: root.pagerSpring }
    // True while the pager is visibly travelling (not just in the spring's last sub-pixel tail).
    readonly property bool pagerMoving: pos.running && (Math.abs(pos.value - pos.target) > 0.01 || Math.abs(pos.velocity) > 0.05)
    readonly property bool pageAnimating: pos.running
    property int targetPage: 0
    function minPage(): real { return editing ? 0 : -1 }
    function maxPage(): real { return editing ? pageCount - 1 : pageCount }
    function goToPage(p: real, instant: bool): void { settlePage(p, instant) }
    // velocity (pages/s, optional): the release velocity of the finger the settle starts with.
    function settlePage(p: real, instant: bool, velocity: var): void {
        p = Motion.clamp(p, minPage(), maxPage())
        targetPage = p
        const home = Motion.clamp(p, 0, store.pageCount - 1)
        if (ShellState.homePage !== home) ShellState.homePage = home
        const lib = p === pageCount && !editing
        if (ShellState.appLibraryOpen !== lib) ShellState.appLibraryOpen = lib
        if (ShellState.reduceMotion || instant) pos.snapTo(p)
        else if (velocity !== undefined) pos.animateTo(p, rules.settleVelocity(p, pos.value, velocity))
        else pos.animateTo(p)
    }
    // Pages/s of the pager (+ towards the next page); for tests and tools.
    readonly property real pageVelocity: pos.velocity

    // Release decision (spec motion 3.5, homescreen 3.1), the same rule mirrored for both directions:
    // a flick of at least `flickVelocity` pt/s that moved at least `flickTravel` pt its way goes one
    // page that way; anything slower goes where the projection rests, half a page either way. At most
    // one page from where the drag started. start/p in pages, v in pages/s, dx/dy the finger's travel.
    // from (optional): the page the pager was on or settling to when the finger came down. A swipe
    // that catches the previous one mid-settle counts from the page that one was going to, so two
    // quick flicks go two pages (it used to count from the nearest page and land on the first one's).
    readonly property real flickVelocity: 250
    readonly property real pagerSlop: 10          // pt the finger moves before a stroke pages
    readonly property real flickTravel: 10
    // How much of the App Library is on screen, for the wallpaper: its dim and blur follow the
    // finger like the rest of the strip instead of springing in after the release.
    Binding {
        target: ShellState
        property: "appLibraryShown"
        value: root.editing ? 0 : Motion.clamp(pos.value - (root.pageCount - 1), 0, 1)
    }
    // The release rule, the rubber band and the finger -> strip mapping (C++, PagerRules).
    PagerRules {
        id: rules
        pageWidth: root.width
        minPage: root.editing ? 0 : -1
        maxPage: root.editing ? root.pageCount - 1 : root.pageCount
        flickVelocity: root.flickVelocity
        flickTravel: root.flickTravel
        springResponse: root.pagerSpring.response
    }
    function dismissTransient(): void {
        menu.open = false
        pickerOpen = false
        confirm.open = false
    }
    function settleNearest(): void { goToPage(Math.round(pos.value), false) }
    Connections {
        target: ShellState
        function onHomePageChanged() {
            if (!ShellState.appLibraryOpen && ShellState.homePage !== Motion.clamp(root.targetPage, 0, root.pageCount - 1))
                root.goToPage(ShellState.homePage, false)
        }
        function onAppLibraryOpenChanged() {
            if (ShellState.appLibraryOpen && root.targetPage !== root.pageCount) root.goToPage(root.pageCount, false)
            else if (!ShellState.appLibraryOpen && root.targetPage === root.pageCount && !root.editing)
                root.goToPage(Motion.clamp(ShellState.homePage, 0, root.pageCount - 1), false)
        }
        function onEditModeChanged() {
            if (!ShellState.editMode) {
                root.cancelDrag()
                menu.open = false
                root.pickerOpen = false
                if (root.dragLayout === null) store.tidy()     // empty pages go when editing ends
                if (root.targetPage > root.pageCount - 1 && !ShellState.appLibraryOpen) root.goToPage(root.pageCount - 1, false)
            } else {
                menu.open = false
                today.editing = false
                if (root.targetPage < 0 || root.targetPage >= root.pageCount) root.goToPage(Motion.clamp(root.targetPage, 0, root.pageCount - 1), false)
            }
        }
        // anything that takes over the screen dismisses transient sheets; a held item goes back
        function onAppVisibleChanged() {
            root.dismissTransient()
            if (ShellState.appVisible) root.abortDrag()
            root.onAppVisibility()
        }
        function onLockedChanged() {
            root.dismissTransient()
            if (ShellState.locked) root.abortDrag()
            root.onLockChange()
        }
        function onLockProgressChanged() { if (ShellState.locked) unlockSpring.snapTo(Motion.clamp(ShellState.lockProgress, 0, 1)) }
        function onScreenOnChanged() { if (!ShellState.screenOn) { root.abortDrag(); root.closeFolder() } }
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
        // Home key / gesture while home is visible (core sets homePage = 0 itself when nothing was open).
        function onHomeRequested() {
            today.editing = false
            if (root.targetPage !== 0) root.goToPage(0, false)
        }
    }
    onPageCountChanged: {
        if (ShellState.appLibraryOpen) { if (targetPage !== pageCount) goToPage(pageCount, false) }
        else if (targetPage > maxPage()) goToPage(maxPage(), false)
    }

    // The App Library has been drawn once (off screen) with its current cards; see the library.
    property bool libraryWarmed: false
    readonly property bool libraryWarming: !libraryWarmed && content.visible && !stage.fingerTracking
                                           && !pos.running && !zoomSpring.running && !unlockSpring.running
    property int _warmFrames: 0
    onLibraryWarmingChanged: _warmFrames = 0
    Connections {
        target: ShellState
        function onDarkModeChanged() { root.libraryWarmed = false }    // other icons and glass
    }

    // Dock and page control fade out towards the App Library and towards Today.
    readonly property real dockOpacity: (1 - Motion.clamp(pos.value - (pageCount - 1), 0, 1)) * (1 - Motion.clamp(-pos.value, 0, 1))
    // The dock also slides down 24 pt over the first half page towards Today / the App Library.
    readonly property real dockSlide: 24 * Motion.clamp(2 * Math.max(pos.value - (pageCount - 1), -pos.value, 0), 0, 1)
    property string pressKey: ""      // item key (or "pill") under the finger, for press feedback
    property string folderKey: ""     // open folder item id ("" = none)
    property var folderApps: []
    property string folderName: ""
    property rect folderOrigin: Qt.rect(0, 0, 0, 0)
    property bool pickerOpen: false
    property string pickerTarget: "home"   // "home" or "today": where the gallery adds
    // A system overlay (Notification Center, Control Center, power sheet, switcher, lock screen)
    // covers the home screen: its strokes belong to that overlay, never to the pager or the
    // search pull underneath (the NC list's overscroll at its top used to open search).
    readonly property bool systemOverlayUp: ShellState.ncOpen || ShellState.ncShown > 0 || ShellState.ccOpen
                                           || ShellState.powerMenuOpen || ShellState.switcherOpen || ShellState.locked
    readonly property bool overlayUp: menu.open || folderView.open || folderView.dragOutActive || confirm.open || pickerOpen

    // ---------------------------------------------------------------- page control faces
    // Dots while the pager moves (and 1.5 s after), while scrubbing and in edit mode; else Search.
    // The 1.5 s hold is an animation, not a Timer: a Timer (re)started from the pager spring's
    // settle trips Qt's animation driver.
    property real dotsHoldLeft: 0
    readonly property bool dotsHold: dotsHoldLeft > 0
    // (a mostly vertical stroke the pager took over shows dots only once it moves the pages)
    readonly property bool pagerTravel: (stage.dragMode === "pager" && Math.abs(pos.value - stage.pageStart) > 0.002) || pagerMoving
    onPagerTravelChanged: {
        dotsHoldAnim.stop()
        if (pagerTravel) dotsHoldLeft = 1
        else dotsHoldAnim.start()
    }
    NumberAnimation { id: dotsHoldAnim; target: root; property: "dotsHoldLeft"; from: 1; to: 0; duration: 1500 }
    readonly property bool dotsFace: editing || (pageCount > 1 && (dotsHold || pagerTravel || stage.dragMode === "scrub"))

    // ---------------------------------------------------------------- long-press peek and lift
    // peek: 0 -> 1 between 0.15 s and 0.5 s of holding still on an item (then the menu commits).
    readonly property bool peekCandidate: tapH.pressed && !stage.ignorePress && !stage.caught && stage.dragMode === ""
                                          && !editing && !menu.open && pressKey !== "" && pressKey.indexOf(":") > 0
                                          && pressKey.indexOf("today:") !== 0
    readonly property real peekRaw: peekCandidate ? Motion.clamp((root._peekHeld - 0.15) / 0.35, 0, 1) : 0
    onPeekRawChanged: { if (peekRaw > 0) peekSpring.snapTo(peekRaw); else peekSpring.animateTo(0) }
    SpringValue { id: peekSpring; preset: Motion.snappy }
    // The hold is timed by this clock, not by tapH.timeHeld: that only advances when the window
    // renders a frame, and an idle home renders none, so a finger resting on an item never grew
    // the peek and the menu just popped at 0.5 s. Runs only during that hold (at most 0.5 s).
    property real _peekHeld: 0
    FrameAnimation {
        running: root.peekCandidate
        onRunningChanged: root._peekHeld = 0
        onTriggered: root._peekHeld = elapsedTime
    }
    readonly property real peekProgress: peekSpring.value
    property string peekKey: ""
    onPeekCandidateChanged: if (peekCandidate) peekKey = pressKey
    readonly property bool menuCommitted: menu.open
    // The item drawn sharp above the blur: the peeked item, then the menu's item until it closed.
    readonly property string liftKey: (menu.open || menu.shown > 0.02) ? menuKey : (peekSpring.value > 0.001 ? peekKey : "")

    // ---------------------------------------------------------------- launch / close / unlock zoom
    // 0 = home content at rest, 1 = zoomed out behind an app (scale 1.12 about the icon, faded).
    SpringValue { id: zoomSpring; preset: Motion.appLaunch }
    // 0 = locked (content scaled 1.25 and transparent) .. 1 = unlocked.
    readonly property var unlockPreset: ({ response: 0.5, dampingFraction: 0.85 })
    SpringValue { id: unlockSpring; preset: root.unlockPreset }
    // Reduce motion: no scale, a plain 200 ms crossfade (local token, see core-request).
    readonly property int reducedFade: 200
    property real fadeOpacity: ShellState.appVisible || (ShellState.locked && ShellState.lockProgress < 1) ? 0 : 1
    Behavior on fadeOpacity { NumberAnimation { id: reducedFadeAnim; objectName: "reducedFadeAnim"; duration: root.reducedFade } }
    property point zoomCenter: Qt.point(width / 2, height / 2)
    property string frontApp: ""
    readonly property real launchZoom: zoomSpring.value
    readonly property real unlockProgress: unlockSpring.value
    readonly property bool contentVisible: !ShellState.appVisible && !ShellState.locked && zoomSpring.value < 0.5
    // The launched app's icon hides while its window is out of it.
    readonly property string launchHiddenApp: !ShellState.reduceMotion && zoomSpring.value > 0.05 ? frontApp : ""
    function onAppVisibility() {
        if (ShellState.appVisible) {
            frontApp = ShellState.launchingAppId !== "" ? ShellState.launchingAppId : ShellState.foregroundAppId
            const o = ShellState.launchOrigin
            const local = mapFromItem(null, o.x + o.width / 2, o.y + o.height / 2)
            zoomCenter = o.width > 0 ? Qt.point(local.x, local.y) : Qt.point(width / 2, height / 2)
            zoomSpring.preset = Motion.appLaunch
            if (ShellState.reduceMotion) zoomSpring.snapTo(1)
            else zoomSpring.animateTo(1)
        } else {
            const r = frontApp !== "" ? iconRect(frontApp) : Qt.rect(0, 0, 0, 0)
            if (r.width > 0) {
                const local = mapFromItem(null, r.x + r.width / 2, r.y + r.height / 2)
                zoomCenter = Qt.point(local.x, local.y)
            } else {
                zoomCenter = Qt.point(width / 2, height / 2)
            }
            zoomSpring.preset = Motion.appClose
            if (ShellState.reduceMotion) zoomSpring.snapTo(0)
            else zoomSpring.animateTo(0)
        }
    }
    Connections {
        target: ShellState
        function onForegroundAppIdChanged() { if (ShellState.appVisible && ShellState.foregroundAppId !== "") root.frontApp = ShellState.foregroundAppId }
    }
    function onLockChange() {
        if (ShellState.locked) unlockSpring.snapTo(Motion.clamp(ShellState.lockProgress, 0, 1))
        else if (ShellState.reduceMotion) unlockSpring.snapTo(1)
        else unlockSpring.animateTo(1)
    }

    // ---------------------------------------------------------------- content
    Item {
        id: content
        objectName: "homeContent"
        anchors.fill: parent
        readonly property real zoomScale: ShellState.reduceMotion ? 1 : Motion.mix(1, 1.12, zoomSpring.value)
        readonly property real unlockScale: ShellState.reduceMotion ? 1 : Motion.mix(1.25, 1, unlockSpring.value)
        opacity: ShellState.reduceMotion ? root.fadeOpacity
                                         : Motion.clamp(1 - zoomSpring.value, 0, 1) * Motion.clamp(unlockSpring.value, 0, 1)
        visible: opacity > 0.002
        transform: [
            Scale { origin.x: root.zoomCenter.x; origin.y: root.zoomCenter.y; xScale: content.zoomScale; yScale: content.zoomScale },
            Scale { origin.x: root.width / 2; origin.y: root.height / 2; xScale: content.unlockScale; yScale: content.unlockScale }
        ]

        // Today page background: the wallpaper blurs and dims as the Today page comes in
        // (local until the wallpaper can read the pager position, CORE-4).
        Material {
            id: todayVeil
            objectName: "todayVeil"
            anchors.fill: parent
            kind: "regular"
            source: Backdrops.wallpaper
            tint: Qt.rgba(0, 0, 0, 0.2)
            opacity: Motion.clamp(-pos.value, 0, 1)
            visible: opacity > 0.01
        }

        Item {
            id: stage
            objectName: "homeStage"
            anchors.fill: parent
            // Blur (pt) and dim of the home content behind the peek / menu / folder.
            readonly property real blurRadius: Math.max(root.peekProgress * 6, menu.shown * 24, folderView.shown * 30)
            readonly property real focusProgress: Math.max(menu.shown, folderView.shown, root.peekProgress * 0.25)
            scale: 1 - 0.04 * folderView.shown
            layer.enabled: blurRadius > 0.2 && root.effectsAvailable
            // Blur Quality: once the blur is strong enough to hide it (blurRadius > 12 pt of 32) the
            // stage is blurred at Theme.blurTexScale px per point; below that it keeps its full
            // resolution, so icons and widgets do not drop in sharpness when a peek or menu starts.
            layer.smooth: true
            layer.textureSize: Theme.blurEfficient && blurRadius > 12 ? Theme.blurTexSize(width, height) : Qt.size(0, 0)
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: Math.min(1, stage.blurRadius / 32)
                blurMax: 32
            }

            Material {
                id: platter
                objectName: "dock"
                x: root.dockSide
                y: root.dockTop + root.dockSlide
                width: root.width - 2 * root.dockSide
                height: root.dockH
                kind: "dock"
                source: Backdrops.wallpaper
                radius: root.dockRadius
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
                // Drawn once ahead of time with the library (libraryWarming), one page off screen,
                // so the first frame of a swipe towards it has nothing left to build.
                visible: pos.value < -0.001 || root.libraryWarming
            }
            AppLibrary {
                id: library
                objectName: "appLibraryPage"
                x: (root.pageCount - pos.value) * root.width
                width: root.width
                height: root.height
                // stays alive during a drag out of it: the finger's grab lives in the library
                visible: pos.value > root.pageCount - 1 + 0.001 || root.externalDrag || root.libraryWarming
                // Its glass is blurred before the first swipe towards it, not on the frame the
                // page starts to follow the finger (see libraryWarmed).
                keepReady: true
                onLaunchRequested: (appId) => root.launchRequested(appId)
                onCardSetChanged: root.libraryWarmed = false
            }
            // The library is hidden until the pager reaches it, so its first frame used to be
            // the first frame of the swipe into it: scene graph nodes for every card, icon
            // textures with their mipmaps, glyphs and the glass shaders, all while the finger
            // was moving. On the phone that one frame took longer than a light flick lasts: the
            // page did not follow, and the flick was lost. The library is drawn once ahead of
            // time instead, one page width off screen, while the home screen rests.
            Connections {
                target: root.Window.window
                enabled: root.libraryWarming
                function onFrameSwapped() {
                    if (++root._warmFrames >= 2) root.libraryWarmed = true
                    else root.Window.window.update()      // one more frame: the first may predate us
                }
            }

            Item { id: dockLayerItem; objectName: "dockLayer"; anchors.fill: parent; z: 1; y: root.dockSlide }
            // All grid items live here, so paging moves one node instead of rewriting every item's x.
            Item { id: pageLayerItem; objectName: "pageLayer"; width: parent.width; height: parent.height; x: -root.pagerOffset; z: 2 }

            // Not a Repeater: delegates are parented to the page or dock layer by HomeItem itself.
            Instantiator {
                id: items
                model: keys
                delegate: HomeItem { home: root }
            }

            PageControl {
                id: pageControl
                objectName: "pageControl"
                z: 3
                count: root.pageCount
                position: Motion.clamp(pos.value, 0, root.pageCount - 1)
                dots: root.dotsFace
                capsule: root.editing || stage.dragMode === "scrub" || root.pressKey === "dots"
                pressed: root.pressKey === "pill"
                x: (root.width - width) / 2
                y: root.pillY + root.dockSlide
                opacity: root.dockOpacity
                visible: opacity > 0.01
                Accessible.role: root.dotsFace ? Accessible.Slider : Accessible.Button
                Accessible.name: root.dotsFace ? qsTr("Page %1 of %2").arg(root.targetPage + 1).arg(root.pageCount) : qsTr("Search")
                Accessible.onIncreaseAction: root.goToPage(Math.min(root.pageCount - 1, root.targetPage + 1), false)
                Accessible.onDecreaseAction: root.goToPage(Math.max(0, root.targetPage - 1), false)
                Accessible.onPressAction: if (!root.dotsFace) ShellState.searchOpen = true
            }

            // Edit mode controls: add widget (left), Done (right), centred in the status band.
            Item {
                id: editBar
                objectName: "editBar"
                z: 3
                width: root.width
                height: root.editBarH
                y: root.editBarY
                opacity: root.editing ? 1 : 0
                scale: root.editing ? 1 : 0.9
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                Item {
                    id: plusButton
                    objectName: "addWidgetButton"
                    x: Theme.margin
                    width: 44
                    height: parent.height
                    scale: root.pressKey === "plus" ? 0.94 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Add widget")
                    Accessible.onPressAction: root.openPicker("home")
                    Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
                    Icon { anchors.centerIn: parent; name: "list-add-symbolic"; size: 16; color: Theme.onWallpaper }
                }
                Item {
                    id: doneButton
                    objectName: "doneButton"
                    x: root.width - Theme.margin - width
                    width: Math.max(64, doneText.implicitWidth + 28)
                    height: parent.height
                    scale: root.pressKey === "done" ? 0.94 : 1
                    Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Done")
                    Accessible.onPressAction: ShellState.editMode = false
                    Material { anchors.fill: parent; kind: "dock"; source: Backdrops.wallpaper; radius: height / 2 }
                    ShellText { id: doneText; anchors.centerIn: parent; text: qsTr("Done"); font: Theme.headline; color: Theme.onWallpaper }
                }
            }

            // ------------------------------------------------------------ input
            property bool ignorePress: false
            // The finger came down on the App Library: its cards and list scroll vertically, so
            // the pager claims the stroke only by sideways travel (axis lock), see dragH.
            property bool libraryTouch: false
            property bool fingerTracking: false   // a finger is down (pagerDrag's centroid)
            property bool caught: false       // this stroke caught the pager moving (strokeStart)
            property bool strokeOpen: false   // strokeStart ran for the finger that is down
            property point trackFrom: Qt.point(0, 0)   // finger travel the pager's offset is measured from
            property bool moved: false
            property string armedKey: ""
            property string dragMode: ""      // "", "pager", "search", "item", "scrub", "stack", "today"
            property real pageStart: 0
            property int pageFrom: 0          // the page the pager was on or settling to at the drag's start
            property point pagerFinger: Qt.point(0, 0)   // finger travel of the pager drag (pt)
            property bool pastDetent: false
            property int scrubPage: -99
            property var stackItem: null
            property point pressPoint: Qt.point(0, 0)

            function inRect(p: var, r: var, grow: var): var {
                const g = grow || 0
                return p.x >= r.x - g && p.x <= r.x + r.width + g && p.y >= r.y - g && p.y <= r.y + r.height + g
            }
            function regionAt(p: var): var {   // chrome regions: "done", "plus", "pill", "dots" or ""
                if (root.editing) {
                    // on a button: the button; in the touch slop around it, a remove badge wins
                    const done = Qt.rect(doneButton.x, editBar.y, doneButton.width, editBar.height)
                    const plus = Qt.rect(plusButton.x, editBar.y, plusButton.width, editBar.height)
                    if (root.minusAt(p, true) !== "") return ""     // on the drawn badge itself
                    if (inRect(p, done)) return "done"
                    if (inRect(p, plus)) return "plus"
                    if (root.minusAt(p) !== "") return ""
                    if (inRect(p, done, 6)) return "done"
                    if (inRect(p, plus, 6)) return "plus"
                }
                if (root.dockOpacity > 0.5) {
                    // 44 pt tall touch target around the 30 pt capsule
                    const r = Qt.rect(pageControl.x, pageControl.y, pageControl.width, pageControl.height)
                    if (inRect(p, r, 8)) return root.dotsFace ? "dots" : "pill"
                }
                return ""
            }

            // The end of every stroke that tapH sees too, also one that never crossed pagerDrag's
            // threshold (its centroid is not reset then): a passive grab sees every release. A caught
            // pager lifted without a swipe settles here (on the App Library: pagerDrag's grabChanged).
            PointHandler {
                id: strokeH
                target: null
                onActiveChanged: if (!active) stage.strokeEnd()
            }
            TapHandler {
                id: tapH
                longPressThreshold: 0.5
                onPressedChanged: {
                    if (pressed) {
                        stage.strokeStart(point.position)
                        if (stage.ignorePress) return
                        const r = stage.regionAt(point.position)
                        root.pressKey = r !== "" ? r : (stage.caught ? "" : root.hit(point.position))
                    } else {
                        root.pressKey = ""
                        holdTimer.stop()
                        stage.armedKey = ""
                        stage.strokeEnd()            // (strokeH ends every stroke too; a second call does nothing)
                        // picked up by holding still after the menu, released without moving: drop
                        if (root.dragKey !== "" && stage.dragMode === "" && !root.externalDrag && !folderView.dragOutActive)
                            root.endItemDrag()
                    }
                }
                onTapped: (point) => {
                    if (stage.ignorePress) return
                    if (stage.caught) return     // a stop tap: it launches nothing (motion spec 3.4)
                    root.handleTap(point.position)
                }
                onLongPressed: {
                    if (stage.ignorePress || stage.caught) return
                    root.handleLongPress(point.position)
                }
            }
            DragHandler {
                id: dragH
                objectName: "pagerDrag"
                target: null
                // On the App Library only sideways travel counts towards the drag threshold: a
                // vertical stroke stays with the library's scrolling, a sideways one pages (and
                // whichever axis crosses its threshold first wins a diagonal one).
                yAxis.enabled: !stage.libraryTouch
                // Fixed rather than the platform's start-drag distance (10 pt on the host, but it
                // depends on the screen's DPI and the platform theme on the phone).
                dragThreshold: root.pagerSlop
                // The finger from the press on, before and after the threshold. This handler sees
                // every stroke on the stage; tapH does not see the ones that start on the App
                // Library (its icons and lists accept the press), which is why the flick velocity
                // used to start at the threshold there and light flicks out of it failed about half
                // the time. A centroid with id -1 is the reset after the finger lifted.
                // (No properties or functions declared on this handler: with them it becomes a QML
                // subtype that, in Qt 6.10, loses the grab to the open folder's DragHandler.)
                // The passive grab it takes on every press is cleared when the finger lifts: the end
                // of a stroke that never crossed the threshold, also on the App Library, where
                // single-point handlers (tapH, strokeH) do not see the press its lists grabbed.
                onGrabChanged: (transition) => transition === PointerDevice.UngrabPassive && !active && stage.strokeEnd()
                onCentroidChanged: {
                    if (centroid.id < 0) {
                        stage.fingerTracking = false
                        stage.strokeEnd()
                        library.scrollLocked = false
                        return
                    }
                    if (!stage.fingerTracking) {     // a new stroke
                        stage.fingerTracking = true
                        fingerV.reset()
                        fingerVY.reset()
                        fingerPos.reset()
                        stage.strokeStart(centroid.pressPosition)
                    }
                    stage.sample(centroid.position)
                    // The pager follows the finger here, once per delivered move: from the press on
                    // when it was caught moving, from the slop on otherwise (dragBegan).
                    if (stage.dragMode === "pager") {
                        const f = fingerPos.resampled(), last = fingerPos.latest()
                        stage.pagerFinger = Qt.point(last.x - stage.pressPoint.x, last.y - stage.pressPoint.y)
                        pos.snapTo(rules.follow(stage.pageStart, f.x - stage.pressPoint.x, stage.trackFrom.x))
                    }
                    // Dominant axis on the App Library: a list that caught the finger (a press on a
                    // list still gliding keeps it) or won a tie at the threshold lets go once the
                    // stroke is more sideways than vertical, so the pager can take it.
                    if (stage.libraryTouch && !active && !library.scrollLocked) {
                        const dx = centroid.position.x - centroid.pressPosition.x
                        const dy = centroid.position.y - centroid.pressPosition.y
                        if (Math.abs(dx) > dragThreshold && Math.abs(dx) > Math.abs(dy))
                            library.scrollLocked = true
                    }
                }
                onActiveChanged: {
                    if (active) stage.dragBegan(centroid.pressPosition, centroid.position)
                    else stage.dragEnded()
                }
                onTranslationChanged: if (active && stage.dragMode !== "pager") stage.dragMoved(translation, centroid.position)
            }
            // Finger velocity of the stroke from the press on (pt/s; motion spec 2.4 rules, the same
            // settings as EdgeSwipeArea: event time, 4 pt roll-off, sparse-report window). Touch moves
            // reach the handlers once per frame, so a quick flick often crosses the drag threshold only on
            // its last frame: sampling from the press keeps the stroke's speed instead of the one or two
            // samples taken after the threshold (whose velocity used to come out as 0).
            VelocityTracker {
                id: fingerV
                eventTime: true
                reversalThreshold: 4
                minSamples: 3
                axis: VelocityTracker.XAxis
            }
            // The same for the vertical strokes (widget stacks, the Today scroll, the search pull): they
            // used a smoothed two-point speed on handler time, which a slow frame or the 1-3 pt a
            // lifting finger rolls back could zero.
            VelocityTracker {
                id: fingerVY
                eventTime: true
                reversalThreshold: 4
                minSamples: 3
                axis: VelocityTracker.YAxis
            }
            // The finger position the pager follows: the touch reports read a few ms before the frame
            // (TouchResampler, as the edge gestures do), so pages move evenly although the panel's
            // reports don't line up with the frames. Off in mock mode and tests (newest report).
            TouchResampler {
                id: fingerPos
                enabled: Theme.edge.resample
                offsetMs: Theme.edge.resampleOffsetMs
                maxExtrapolationMs: Theme.edge.resampleMaxExtrapolationMs
            }
            function sample(p: var): void {
                fingerV.addSample(p.x, p.y)
                fingerVY.addSample(p.x, p.y)
                fingerPos.addSample(p.x, p.y)
            }
            // Vertical finger velocity at release (pt/s, down positive); 0 when it rested 80 ms.
            function releaseVelocity(): var { return fingerVY.releaseVelocity().y }

            // The start of a stroke, from whichever handler sees the press first: tapH does not see
            // presses on the App Library (its icons and lists accept them), pagerDrag sees them all.
            // A pager that is still moving is caught (motion spec 3.4, 3.5): it stops on this frame
            // exactly where it is, and the stroke belongs to the pager from the press on. It follows
            // the finger from the first move, without the slop and without asking whether the stroke
            // is vertical (search, a widget stack, the Today scroll): the sheet is in the hand.
            function strokeStart(p: var): void {
                // the other handler already started this stroke
                if (strokeOpen && Math.abs(p.x - pressPoint.x) < 0.5 && Math.abs(p.y - pressPoint.y) < 0.5) return
                strokeOpen = true
                if (dragMode === "pager" && !dragH.active) dragMode = ""   // a lost stroke's catch
                ignorePress = root.overlayUp || root.systemOverlayUp
                caught = false
                moved = false
                armedKey = ""
                pressPoint = p
                libraryTouch = !root.editing && pos.value > root.pageCount - 0.5
                library.stopTap = false
                if (ignorePress) return
                if (root.pagerMoving && root.dragKey === "" && !menu.open) {
                    pos.stop()
                    caught = true
                    dragMode = "pager"
                    pageStart = rules.unbanded(pos.value)
                    pageFrom = root.targetPage
                    trackFrom = Qt.point(0, 0)
                    pagerFinger = Qt.point(0, 0)
                    library.stopTap = true      // a press on the sliding library opens nothing either
                    if (libraryTouch) library.scrollLocked = true
                }
            }
            // The end of every stroke (pagerDrag's centroid reset). A caught pager that never passed
            // the slop is released here (pagerDrag never became active, so dragEnded does not run).
            function strokeEnd(): void {
                strokeOpen = false
                if (dragMode === "pager" && !dragH.active) {
                    dragMode = ""
                    library.scrollLocked = false
                    const v = -fingerV.releaseVelocity().x / root.width   // pages/s; 0 if it rested 80 ms
                    root.settlePage(rules.releaseTarget(pageStart, pos.value, v, pagerFinger.x, pagerFinger.y, pageFrom), false, v)
                } else if (dragMode === "" && !dragH.active && !pos.running && root.dragKey === ""
                           && Math.abs(pos.value - Math.round(pos.value)) > 0.0005) {
                    root.settleNearest()       // never leave the pages between two pages
                }
            }
            function dragBegan(press: var, cur: var): void {
                if (caught && dragMode === "pager") {     // caught: already the pager's since the press
                    root.pressKey = ""
                    holdTimer.stop()
                    if (libraryTouch) library.scrollLocked = true
                    return
                }
                dragMode = ""
                if (ignorePress) return
                root.pressKey = ""
                holdTimer.stop()
                if (root.dragKey !== "") {    // already picked up by holding: it follows the finger
                    dragMode = "item"
                    root.updateDrag(cur)
                    return
                }
                const key = root.hit(press)
                if (menu.open) {
                    if (armedKey !== "" && key === armedKey && root.isMovable(key)) {
                        ShellState.editMode = true
                        menu.open = false
                        dragMode = "item"
                        root.beginDrag(key, cur, press)
                        Haptics.impact(Haptics.Light)
                    }
                    return
                }
                if (root.editing && key !== "" && root.isMovable(key)) {
                    dragMode = "item"
                    root.beginDrag(key, cur, press)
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
                // vertical: a stack pages itself, the Today page scrolls, a pull down opens search
                if (Math.abs(dy) > Math.abs(dx)) {
                    const d = key !== "" ? root.delegateOf(key) : null
                    if (!root.editing && d && d.kind === "widget" && d.widgetHost.stack && d.widgetHost.stack.count > 1) {
                        dragMode = "stack"
                        stackItem = d.widgetHost.stack
                        stackItem.beginExternalDrag()
                        return
                    }
                    if (pos.value < -0.5 && pos.value > -1.5) {
                        dragMode = "today"
                        today.scrollBegin()
                        return
                    }
                    if (dy > 0 && !root.editing && !root.systemOverlayUp && !ShellState.folderOpen && !ShellState.appLibraryOpen
                               && !ShellState.searchOpen && ShellState.searchProgress === 0
                               && pos.value > -0.5 && pos.value < root.pageCount - 0.5) {
                        dragMode = "search"
                        pastDetent = false
                        return
                    }
                }
                // Everything else pages, including a stroke that starts steeply upwards: a thumb's
                // arc often does, and nothing else on a page wants it (it used to be dropped).
                dragMode = "pager"
                // a stroke that starts while the last settle runs counts from where that one goes
                pageFrom = pos.running ? root.targetPage : Math.round(pos.value)
                pos.stop()
                pageStart = rules.unbanded(pos.value)
                pagerFinger = Qt.point(dx, dy)
                // no jump at the start (motion spec 3.1): the page moves from where the finger
                // crossed the slop, so its offset is measured from there
                const f = fingerPos.resampled()
                trackFrom = Qt.point(f.x - pressPoint.x, f.y - pressPoint.y)
                // the library's lists drop whatever drag they began: the pager has the finger now
                if (libraryTouch) library.scrollLocked = true
            }
            function dragMoved(tr: var, cur: var): void {
                if (dragMode === "search") {
                    const p = Motion.clamp(tr.y / root.searchTravel, 0, 1)
                    ShellState.searchProgress = p
                    const past = p > 0.5
                    if (past !== pastDetent) { pastDetent = past; Haptics.selection() }
                } else if (dragMode === "item") {
                    root.updateDrag(Qt.point(cur.x, cur.y))
                } else if (dragMode === "scrub") {
                    const page = pageControl.indexAt(cur.x - pageControl.x)
                    if (page !== scrubPage) {
                        if (scrubPage !== -99) Haptics.selection()
                        scrubPage = page
                        root.goToPage(page, true)     // scrubbing jumps, no page slide
                    }
                } else if (dragMode === "stack") {
                    stackItem.externalDragTo(tr.y)
                } else if (dragMode === "today") {
                    today.scrollTo(tr.y)
                }
            }
            function dragEnded(): void {
                const mode = dragMode
                dragMode = ""
                library.scrollLocked = false
                if (mode === "pager") {
                    const v = -fingerV.releaseVelocity().x / root.width   // pages/s; 0 if it rested 80 ms
                    root.settlePage(rules.releaseTarget(pageStart, pos.value, v, pagerFinger.x, pagerFinger.y, pageFrom), false, v)
                } else if (mode === "search") {
                    const v = releaseVelocity() / root.searchTravel     // progress/s
                    const p = ShellState.searchProgress
                    const open = p > 0.2 && Motion.project(p, v, 0.99) > 0.5
                    ShellState.searchOpen = open
                    ShellState.searchProgress = 0
                } else if (mode === "item") {
                    if (!root.externalDrag) root.endItemDrag()
                } else if (mode === "stack") {
                    if (stackItem) stackItem.endExternalDrag(releaseVelocity())
                    stackItem = null
                } else if (mode === "today") {
                    today.scrollEnd(releaseVelocity())
                }
            }
        }

        // Peek / menu veil over the (blurred) home content; the lifted item sits above it.
        Rectangle {
            id: peekVeil
            objectName: "peekVeil"
            anchors.fill: parent
            color: "black"
            opacity: Math.max(root.peekProgress * 0.1, menu.shown * 0.25)
                     + (root.effectsAvailable ? 0 : 0.1 * Math.min(1, stage.blurRadius / 24))
            visible: opacity > 0.002
        }
        Item { id: liftDockLayerItem; objectName: "liftDockLayer"; anchors.fill: parent; y: root.dockSlide }
        Item { id: liftLayerItem; objectName: "liftLayer"; width: parent.width; height: parent.height; x: -root.pagerOffset }
    }

    readonly property real searchTravel: 260
    property alias dotsItem: pageControl

    // ---------------------------------------------------------------- hit testing and taps
    // Key of the item under p (scene coordinates), "" if none. Today widgets: "today:<id>".
    function hit(p: var): var {
        if (pos.value < -0.5 && pos.value > -1.5) {
            const t = today.hitAt(p)
            return t.kind === "widget" ? "today:" + t.id : ""
        }
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (!d || !d.visible || d.kind === "" || d.dragging) continue
            if (d.isDock && dockOpacity < 0.5) continue
            if (!d.isDock && d.page !== Math.round(pos.value)) continue
            const r = d.hitRect
            const x0 = d.sceneX() + r.x, y0 = d.y + r.y + (d.isDock ? dockSlide : 0)
            if (p.x >= x0 && p.x <= x0 + r.width && p.y >= y0 && p.y <= y0 + r.height)
                return d.key
        }
        return ""
    }
    function isMovable(key: var): var { return key.indexOf("today:") !== 0 }
    // Key of the item whose remove badge is under p (edit mode), "". The touch target is 44 x 44;
    // `onBadge`: only the drawn 22 pt badge (plus 2 pt).
    function minusAt(p: var, onBadge: var): var {
        for (let i = 0; i < items.count; ++i) {
            const d = items.objectAt(i)
            if (!d || !d.visible || d.kind === "" || d.dragging) continue
            if (d.isDock ? dockOpacity < 0.5 : d.page !== Math.round(pos.value)) continue
            const m = d.mapFromItem(root, p.x, p.y)
            const mr = d.minusRect
            if (onBadge) {
                if (Math.hypot(m.x - (mr.x + mr.width / 2), m.y - (mr.y + mr.height / 2)) <= 13) return d.key
            } else if (m.x >= mr.x && m.x <= mr.x + mr.width && m.y >= mr.y && m.y <= mr.y + mr.height) {
                return d.key
            }
        }
        return ""
    }
    function handleTap(p: var): void {
        if (pos.value < -0.5 && pos.value > -1.5) { handleTodayTap(p); return }
        const r = stage.regionAt(p)
        if (r === "done") { Haptics.selection(); ShellState.editMode = false; return }
        if (r === "plus") { openPicker("home"); return }
        if (editing) {
            const mk = minusAt(p)
            if (mk !== "") { requestRemove(mk); return }
        }
        if (r === "pill") { ShellState.searchOpen = true; return }
        if (r === "dots") {
            // left / right of the current dot: previous / next page
            const cur = Motion.clamp(targetPage, 0, pageCount - 1)
            const dotX = pageControl.x + pageControl.dotsFace.x + (cur + 0.5) * pageControl.dotsFace.pitch
            goToPage(p.x < dotX ? cur - 1 : cur + 1, false)
            Haptics.selection()
            return
        }
        const key = hit(p)
        if (key === "") {
            if (editing) ShellState.editMode = false      // tap on empty wallpaper leaves edit mode
            return
        }
        if (editing) {
            const d = delegateOf(key)
            if (d && d.kind === "folder") openFolder(key)
            return
        }
        activate(key)
    }
    // Launch / open what an item stands for (tap, accessibility press, tap on the lifted item).
    function activate(key: var): void {
        const d = delegateOf(key)
        if (!d) return
        if (d.kind === "app") launch(d.appId, restRect(d.iconBox))
        else if (d.kind === "folder") openFolder(key)
        else if (d.kind === "widget") {
            const appId = W.WidgetCatalog.appFor(d.widgetId, d.widgetItem)
            if (appId !== "") launch(appId, restRect(d.widgetHost))
        }
    }
    function launch(appId: var, rect: var): var {
        if (ShellState.launchingAppId === appId) return   // already zooming open: a second tap must not rewrite the origin
        ShellState.launchOrigin = rect
        ShellState.launchingAppId = appId
        launchRequested(appId)
        AppModel.launch(appId)
    }
    function openPicker(target: var): void {
        pickerTarget = target
        pickerOpen = true
    }

    // ---------------------------------------------------------------- Today page input
    function handleTodayTap(p: var): void {
        const t = today.hitAt(p)
        if (t.kind === "search") { ShellState.searchOpen = true; return }
        if (t.kind === "edit") { Haptics.selection(); today.editing = !today.editing; return }
        if (t.kind === "add") { openPicker("today"); return }
        if (t.kind === "minus") { requestRemove("today:" + t.id); return }
        if (t.kind === "widget" && !today.editing) {
            const h = today.widgetItem(t.id)
            const appId = h ? W.WidgetCatalog.appFor(h.host.widgetId, h.host.item) : ""
            if (appId !== "") launch(appId, restRect(h))
            return
        }
        if (t.kind === "" && today.editing) today.editing = false
    }

    // ---------------------------------------------------------------- long press
    property string menuKey: ""
    // After the menu commits, holding still 1 s more enters edit mode with the item picked up.
    Timer {
        id: holdTimer
        interval: 1000
        onTriggered: {
            if (!tapH.pressed || !menu.open || stage.armedKey === "" || !root.isMovable(stage.armedKey)) return
            const key = stage.armedKey
            ShellState.editMode = true
            menu.open = false
            root.beginDrag(key, stage.pressPoint)
        }
    }
    function handleLongPress(p: var): void {
        if (editing || overlayUp) return
        const onHomePage = pos.value > -0.5 && pos.value < pageCount - 0.5
        const key = hit(p)
        if (key === "") {
            // empty wallpaper of a home page: edit mode
            if (onHomePage && stage.regionAt(p) === "") {
                Haptics.impact(Haptics.Light)
                ShellState.editMode = true
            }
            return
        }
        if (!isMovable(key)) return
        const d = delegateOf(key)
        if (!d) return
        menuKey = key
        stage.armedKey = key
        pressKey = ""
        // the item's resting rect (without the peek scale it has right now)
        const r = d.kind === "widget" ? d.widgetHost : d.iconBox
        const rp = r.mapToItem(d, 0, 0)
        menu.itemRect = Qt.rect(d.sceneX() + rp.x, d.y + rp.y + (d.isDock ? dockSlide : 0), r.width, r.height)
        menu.anchor = d.isDock ? (d.slot.col < d.slot.dockCount / 2 ? "left" : "right")
                    : (d.kind === "widget" && d.slot.w >= 4) ? "center"
                    : (d.slot.col + d.slot.w / 2 <= 2 ? "left" : "right")
        menu.rows = menuRows(d)
        Haptics.impact(Haptics.Medium)
        menu.open = true
        holdTimer.restart()
    }
    // Menu rows for an item, nearest the item first (spec 5.2).
    function menuRows(d: var): var {
        const edit = { id: "edit", label: qsTr("Edit Home Screen"), icon: "document-edit-symbolic" }
        if (d.kind === "folder")
            return [{ id: "rename", label: qsTr("Rename"), icon: "document-edit-symbolic" }, edit,
                    { id: "remove", label: qsTr("Remove Folder"), icon: "list-remove-symbolic", destructive: true }]
        if (d.kind === "widget") {
            if (d.widgetId === "stack")
                return [edit, { id: "remove", label: qsTr("Remove Stack"), icon: "list-remove-symbolic", destructive: true }]
            const rows = []
            const sizes = W.WidgetCatalog.sizes(d.widgetId)
            if (sizes.length > 1) rows.push({ id: "sizes", type: "sizes", sizes: sizes, current: d.itemData.size, label: qsTr("Size") })
            rows.push(edit)
            rows.push({ id: "remove", label: qsTr("Remove Widget"), icon: "list-remove-symbolic", destructive: true })
            return rows
        }
        return [edit, { id: "remove", label: qsTr("Remove App"), icon: "list-remove-symbolic", destructive: true }]
    }
    ContextMenu {
        id: menu
        objectName: "contextMenu"
        z: 10
        anchors.fill: parent
        onOpenChanged: if (!open) holdTimer.stop()
        onDismissed: open = false
        onLiftedTapped: {
            open = false
            root.activate(root.menuKey)
        }
        onTriggered: (id, arg) => {
            open = false
            if (id === "edit") ShellState.editMode = true
            else if (id === "remove") root.requestRemove(root.menuKey)
            else if (id === "rename") { root.openFolder(root.menuKey); folderView.beginRename() }
            else if (id === "size") { store.resizeWidget(root.menuKey, arg); Haptics.impact(Haptics.Light) }
        }
    }

    // ---------------------------------------------------------------- remove
    property string removeKey: ""
    function requestRemove(key: var): void {
        if (key.indexOf("today:") === 0) {
            removeKey = key
            confirm.title = qsTr("Remove widget?")
            confirm.message = ""
            confirm.confirmText = qsTr("Remove")
            confirm.open = true
            return
        }
        const it = store.item(key)
        if (!it) return
        removeKey = key
        confirm.extraText = ""
        if (it.type === "widget") {
            confirm.title = it.widget === "stack" ? qsTr("Remove stack?") : qsTr("Remove widget?")
            confirm.message = ""
            confirm.confirmText = qsTr("Remove")
        } else if (it.type === "app") {
            const app = AppModel.app(it.appId)
            confirm.title = qsTr("Remove “%1”?").arg(app.name)
            confirm.confirmText = qsTr("Remove from Home Screen")
            if (app.isAppImage) {
                // Downloaded apps (AppImages) can leave the phone entirely.
                confirm.message = qsTr("Delete the app and its files, or keep it in the App Library.")
                confirm.extraText = qsTr("Delete App")
            } else {
                confirm.message = qsTr("It stays in the App Library.")
            }
        } else {
            confirm.title = qsTr("Remove folder “%1”?").arg(it.name)
            confirm.message = qsTr("Its apps stay in the App Library.")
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
            const key = root.removeKey
            root.removeKey = ""
            if (key === "") return
            if (key.indexOf("today:") === 0) store.removeToday(key.substring(6))
            else {
                const inFolder = folderView.open && key.indexOf("app:") === 0 && store.find(key) && store.find(key).where === "folder"
                store.remove(key)
                if (inFolder) root.refreshFolder()
            }
            Haptics.impact(Haptics.Light)
        }
        onExtraConfirmed: {
            const it = root.removeKey !== "" ? store.item(root.removeKey) : null
            root.removeKey = ""
            // The entry leaves the home screen with the app (uninstalled apps are dropped).
            if (it && it.type === "app" && AppModel.uninstall(it.appId))
                Haptics.impact(Haptics.Medium)
        }
        onCanceled: root.removeKey = ""
    }

    // ---------------------------------------------------------------- folders
    function firstFolderKey(): var {
        for (const s of slotList) if (s.item.type === "folder" && !s.dock) return s.key
        return ""
    }
    function refreshFolder(): void {
        if (folderKey === "") return
        const it = store.item(folderKey)
        if (!it || it.type !== "folder") { closeFolder(); return }
        folderApps = it.apps
        folderName = it.name
    }
    function openFolder(key: var): void {
        const d = delegateOf(key)
        if (!d) return
        folderKey = key
        folderOrigin = d.iconBox.mapToItem(root, 0, 0, d.iconBox.width, d.iconBox.height)
        refreshFolder()
        ShellState.folderOpen = true
        Haptics.impact(Haptics.Light)
    }
    function closeFolder(): void {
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
        onAddRequested: (widget, size) => {
            if (root.pickerTarget === "today") store.addTodayWidget(widget, size)
            else root.addWidget(widget, size)
            Haptics.impact(Haptics.Light)
        }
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

    // finger: where the finger is now; grab: where it pressed (default: finger), so the item keeps
    // its offset to the finger from the moment it was touched.
    function beginDrag(key: var, finger: var, grab: var): void {
        const d = delegateOf(key)
        if (!d) return
        dragLayout = store.layout
        const f = L.find(dragLayout, key)
        _srcPage = f && f.where !== "dock" ? f.page : -1
        const sx = d.sceneX(), sy = d.y + (d.isDock ? dockSlide : 0)
        const g = grab === undefined ? finger : grab
        grabOffset = Qt.point(g.x - sx, g.y - sy)
        dragOrigin = Qt.point(sx, sy)
        mergeTarget = ""
        _pendingKey = ""
        _appliedKey = ""
        dragKey = key
        Haptics.impact(Haptics.Light)
        updateDrag(finger)
    }
    // An app dragged out of an open folder continues as a drag on the home grid.
    function beginDragOut(appId: var, finger: var, grab: var): void {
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
    function updateDrag(finger: var): void {
        if (dragKey === "") return
        _finger = finger
        dragOrigin = Qt.point(finger.x - grabOffset.x, finger.y - grabOffset.y)
        const want = finger.x < edgeZone ? -1 : (finger.x > width - edgeZone ? 1 : 0)
        if (want !== _edgeWant) {
            _edgeWant = want
            edgeTimer.stop()
            edgeTimer.interval = 550
            if (want !== 0) edgeTimer.restart()
        }
        computeCandidate()
    }
    // Candidate from the dragged item's centre (spec 8.2).
    function computeCandidate(): void {
        const dragged = L.itemById(dragLayout, dragKey)
        if (!dragged) return
        const d = delegateOf(dragKey)
        const cw = d ? d.width : cellW
        const hgt = dragged.type === "widget" ? widgetHeight(L.spanOf(dragged).h) : iconSize
        const c = Qt.point(dragOrigin.x + cw / 2, dragOrigin.y + hgt / 2)
        // over the status band or the edit bar: keep the last candidate
        if (c.y < Math.max(Theme.statusBarHeight, editBarY + editBarH)) { candTimer.stop(); _pendingKey = ""; return }
        // the dock (apps only)
        if (dragged.type === "app" && c.y > dockTop - 6) {
            const others = dragLayout.dock.filter(i => i.id !== dragKey)
            if (others.length < L.DOCK_MAX) {
                setCandidate({ kind: "dock", index: dockIndexAt(c.x, others.length + 1) })
            } else {
                candTimer.stop()        // full dock: nothing shifts; a drop keeps the last grid slot
                _pendingKey = ""
            }
            return
        }
        const page = Motion.clamp(targetPage, 0, dragLayout.pages.length)
        const px = c.x - (page - pos.value) * width - gridX0
        const py = c.y - gridY0
        const rest = (dragLayout.pages[page] || []).filter(i => i.id !== dragKey)
        const res = L.pack(rest)
        if (dragged.type === "app") {
            // the central 60 % (36 x 36) of another app or folder tile: merge
            const shown = L.pack(dragLayout.pages[page] || [])
            for (const s of shown.slots) {
                if (s.item.id === dragKey || s.w !== 1 || s.h !== 1 || (s.item.type !== "app" && s.item.type !== "folder")) continue
                if (s.item.type === "folder" && s.item.apps.length >= L.FOLDER_MAX) continue
                const cx = (s.col + 0.5) * cellW, cy = s.row * rowH + iconSize / 2
                if (Math.abs(px - cx) <= iconSize * 0.3 && Math.abs(py - cy) <= iconSize * 0.3) {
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
    function setCandidate(c: var): void {
        const k = c.kind + ":" + (c.page === undefined ? "" : c.page) + ":" + (c.index === undefined ? "" : c.index) + ":" + (c.target || "")
        if (k === _appliedKey) { candTimer.stop(); _pendingKey = ""; return }
        if (k === _pendingKey) return
        // leaving a merge target shrinks its platter back at once
        if (mergeTarget !== "" && c.kind !== "merge") { mergeTarget = ""; _appliedKey = "" }
        _pendingKey = k
        _pending = c
        candTimer.interval = c.kind === "merge" ? 450 : 100
        candTimer.restart()
    }
    function applyCandidate(): void {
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
                if (others.length === 0 || last + 1 >= L.MAX_PAGES) return
                t = last + 1
            }
            if (t < 0) return
            root.targetPage = t
            if (ShellState.reduceMotion) pos.snapTo(t)
            else pos.animateTo(t)
            Haptics.selection()
            root._appliedKey = ""
            root.computeCandidate()
            interval = 700          // keeps flipping while held
            restart()
        }
    }
    function endItemDrag(): void {
        if (dragKey === "") return
        candTimer.stop()
        edgeTimer.stop()
        _edgeWant = 0
        externalDrag = false
        if (_pendingKey !== "" && _pending && _pending.kind !== "merge") applyCandidate()
        const key = dragKey
        const merge = mergeTarget
        let next = dragLayout
        if (merge !== "") {
            const base = L.find(store.layout, key) ? store.layout : L.normalize(L.clone(dragLayout))
            const t = L.itemById(base, merge)
            if (t && t.type === "folder") next = L.addToFolder(base, merge, key)
            else if (t) {
                const da = L.itemById(base, key)
                const name = AppCategories.folderName(da && da.appId ? AppModel.app(da.appId).categories : [],
                                                      AppModel.app(t.appId).categories)
                next = L.createFolder(base, merge, key, name)
            }
            Haptics.notification(Haptics.Success)
        } else {
            next = L.normalize(L.clone(dragLayout))
            Haptics.impact(Haptics.Light)
        }
        mergeTarget = ""
        store.commit(next)
        store.reconcile()      // the app list may have changed while the finger was down
        dragKey = ""
        dragLayout = null
        const pg = store.find(key)
        goToPage(pg && pg.where !== "dock" && pg.page !== undefined ? pg.page : Motion.clamp(targetPage, 0, store.pageCount - 1), false)
    }
    // Leaving edit mode commits a drag in progress.
    function cancelDrag(): void { if (dragKey !== "") endItemDrag() }
    // Lock, screen off or an app coming to front during a drag: the item goes back where it was.
    function abortDrag(): void {
        if (dragKey === "") return
        candTimer.stop()
        edgeTimer.stop()
        _edgeWant = 0
        externalDrag = false
        mergeTarget = ""
        dragLayout = null
        dragKey = ""
        if (ShellState.editMode) ShellState.editMode = false
    }
}
