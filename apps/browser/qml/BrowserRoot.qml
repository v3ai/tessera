// BrowserRoot - the whole browser: tabs (one engine each), the bottom address bar, suggestions,
// the tab overview, the library / share / reader sheets and toasts.
//
// Tabs are rows of `tabsModel` ({tabId, privateTab, startUrl}); a Repeater builds one BrowserTab per
// row and `tabItems` mirrors them. A tab is "private" when its row says so: such tabs use the
// off-the-record profile and never reach the history.
import QtQuick
import Tessera.Kit

Item {
    id: root
    objectName: "browserRoot"

    // URLs the browser opens with ("" = start page). Mock mode shows three sample tabs.
    // URLs given on the command line (`%u`) open as extra tabs (mock) or instead of the start page.
    property var initialTabs: BrowserEnv.mock
        ? ["https://orchard.example/pruning-in-march", "", "https://harbor.example/tides"].concat(BrowserEnv.startUrls)
        : (BrowserEnv.startUrls.length > 0 ? BrowserEnv.startUrls : [""])

    // Tabs come back at the next start (spec 5.5); off in mock mode so screenshots stay stable.
    property bool restoreTabs: !BrowserEnv.mock
    // browser.json; empty: the app's data dir (a seeded mock store in mock mode).
    property string storagePath: ""

    readonly property alias store: dataStore
    readonly property alias tabsModel: tabsModel
    property var tabItems: []
    property int currentIndex: 0
    readonly property Item currentTab: currentIndex >= 0 && currentIndex < tabItems.length ? tabItems[currentIndex] : null
    readonly property bool currentPrivate: currentTab ? currentTab.isPrivate : false
    readonly property int tabCount: tabsModel.count
    property bool editing: false
    property bool typed: false                // the user changed the address text (else suggestions show favorites)
    readonly property bool overviewOpen: _overviewOpen
    readonly property real barCollapse: collapse
    readonly property real barHeight: bar.stripHeight
    readonly property alias addressBar: bar
    readonly property alias library: library
    // Bar layout (spec 5.1 / 5.11): "compact" (default) or "bottom"; kept in browser.json.
    property string barLayout: store.settingsRevision >= 0 ? store.setting("browser.layout", "compact") : "compact"
    function setBarLayout(l) { store.setSetting("browser.layout", l) }

    // The collapsed bar (slim strip + home indicator): the web content always ends here.
    readonly property real collapsedBarHeight: 4 + 28 + KitTheme.safeBottom

    property real collapseRaw: 0               // follows the page scroll 1:1
    property real collapse: editing ? 0 : collapseRaw
    Behavior on collapse { KitSpringBehavior { preset: KitMotion.snappy } }

    property bool _overviewOpen: false
    property int _nextId: 1
    property real _lastY: 0

    // ------------------------------------------------------------------ public API
    // `at`: insert there (links open next to their opener); default: at the end.
    function newTab(url, isPrivate, select, at) {
        const i = at === undefined || at < 0 || at > tabsModel.count ? tabsModel.count : at
        tabsModel.insert(i, { tabId: _nextId++, privateTab: !!isPrivate, startUrl: url || "", savedTitle: "", lazy: false })
        if (tabsModel.count > 1 && i <= currentIndex)
            currentIndex++                                  // the current tab moved one slot right
        if (select === undefined || select)
            selectTab(i)
        return i
    }
    function selectTab(i) {
        if (i < 0 || i >= tabsModel.count)
            return
        _lastY = 0
        _upTravel = 0
        collapseRaw = 0
        currentIndex = i
        _lastY = currentTab ? currentTab.scrollY : 0
        if (editing)
            endEditing()
    }
    function groupIndices(priv) {
        const out = []
        for (let i = 0; i < tabsModel.count; ++i)
            if (tabsModel.get(i).privateTab === priv)
                out.push(i)
        return out
    }
    function neighbor(dir) {
        const list = groupIndices(currentPrivate)
        const p = list.indexOf(currentIndex) + dir
        return p >= 0 && p < list.length ? list[p] : -1
    }
    function closeTab(i) {
        if (i < 0 || i >= tabsModel.count)
            return
        const priv = tabsModel.get(i).privateTab
        const wasCurrent = i === currentIndex
        const group = groupIndices(priv)
        const pos = group.indexOf(i)
        const survivor = group.length > 1 ? (pos + 1 < group.length ? group[pos + 1] - 1 : group[pos - 1]) : -1
        tabsModel.remove(i)
        // tabItems shrinks through the Repeater; keep the index consistent right away.
        if (wasCurrent) {
            if (survivor >= 0) {
                currentIndex = Math.min(survivor, tabsModel.count - 1)
            } else if (tabsModel.count > 0) {
                const other = groupIndices(!priv)
                currentIndex = other.length > 0 ? other[other.length - 1] : 0
            } else {
                currentIndex = 0
            }
        } else if (i < currentIndex) {
            currentIndex--
        }
        if (tabsModel.count === 0)
            newTab("", false)
        else if (group.length === 1 && !priv && groupIndices(false).length === 0)
            newTab("", false, false)
        collapseRaw = 0
    }
    // Closes every tab of index's group except that one.
    function closeOtherTabs(index) {
        if (index < 0 || index >= tabsModel.count)
            return
        const keepId = tabsModel.get(index).tabId
        const priv = tabsModel.get(index).privateTab
        for (let i = tabsModel.count - 1; i >= 0; --i)
            if (tabsModel.get(i).privateTab === priv && tabsModel.get(i).tabId !== keepId)
                closeTab(i)
        for (let j = 0; j < tabsModel.count; ++j)
            if (tabsModel.get(j).tabId === keepId)
                currentIndex = j
    }
    function openUrl(text) {
        if (BrowserEnv.isExternalScheme(text.trim())) {
            openExternal(text.trim())
            return
        }
        const u = UrlUtil.resolve(text)
        if (u === "" || !currentTab)
            return
        currentTab.load(u)
    }
    // tel:, mailto:, tessera-settings:, ... belong to other apps.
    function openExternal(u) {
        if (BrowserEnv.openExternally(u))
            showToast("Opening " + BrowserEnv.externalAppName(u))
        else
            showToast("No app can open this link")
    }

    // ------------------------------------------------------------------ site permissions
    // Requests wait in a queue; a remembered answer for (host, kind) is applied without asking.
    property var _permissionQueue: []
    readonly property var permissionWords: ({
        "location": "your location", "camera": "your camera", "microphone": "your microphone",
        "camera-microphone": "your camera and microphone", "notifications": "send you notifications"
    })
    function requestPermission(req, isPrivate) {
        const saved = store.permission(req.host, req.kind)
        if (saved === "allow") { req.grant(); return }
        if (saved === "deny") { req.deny(); return }
        req.isPrivate = !!isPrivate
        _permissionQueue = _permissionQueue.concat([req])
        if (_permissionQueue.length === 1)
            _askNextPermission()
    }
    function _askNextPermission() {
        if (_permissionQueue.length === 0)
            return
        const req = _permissionQueue[0]
        const what = permissionWords[req.kind] || req.kind
        permissionAlert.title = req.kind === "notifications"
            ? "“" + req.host + "” would like to " + what
            : "“" + req.host + "” would like to use " + what
        permissionAlert.present()
    }
    function _answerPermission(allow) {
        const req = _permissionQueue[0]
        _permissionQueue = _permissionQueue.slice(1)
        if (req) {
            if (!req.isPrivate)                 // private tabs never leave a trace
                store.setPermission(req.host, req.kind, allow ? "allow" : "deny")
            if (allow) req.grant(); else req.deny()
        }
        Qt.callLater(_askNextPermission)
    }
    function beginEditing() {
        if (!currentTab || overviewOpen)
            return
        collapseRaw = 0
        typed = false
        editing = true
        bar.beginEdit(currentTab.showsStart ? "" : currentTab.url)
    }
    function endEditing() {
        editing = false
        bar.endEdit()
        Qt.inputMethod.hide()
    }
    function showOverview() {
        if (editing)
            endEditing()
        overview.privateGroup = currentPrivate
        overview.revealCard(currentIndex)
        _aimZoom(currentIndex)
        _overviewOpen = true
        Qt.callLater(overview.refreshThumbnails)
        thumbTimer.restart()
    }
    function hideOverview() {
        if (_overviewOpen)
            _aimZoom(currentIndex)
        _overviewOpen = false
    }

    // Zoom between the page and its card (spec 5.5): the tab layer scales into / out of the card's
    // thumbnail frame while the overview fades in over its background.
    property rect _zoomRect: Qt.rect(0, 0, width, height)
    readonly property bool zoomTransition: !KitMotion.reduced && GraphicsInfo.api !== GraphicsInfo.Software
    function _aimZoom(i) {
        overview.zoomIndex = i
        const r = overview.cardRect(i)
        _zoomRect = r ? r : Qt.rect(width * 0.25, height * 0.25, width * 0.5, height * 0.5)
    }
    // Back / forward list (spec 5.1): long press on back (or forward), up to 10 entries, nearest
    // first, each "title · host".
    property var _historyRows: []
    function showHistoryMenu(item, dir) {
        if (!currentTab)
            return
        const list = dir < 0 ? currentTab.backList : currentTab.forwardList
        if (list.length === 0)
            return
        _historyRows = list
        historyMenu.popupFrom(item, item.width / 2, 0, list.map((e) => ({
            text: e.title !== "" && e.title !== UrlUtil.displayHost(e.url) ? e.title + " · " + UrlUtil.displayHost(e.url)
                                                                         : UrlUtil.displayHost(e.url),
            icon: "globe"
        })))
    }

    // Tabs menu: long press on Done or on the toolbar's tabs button.
    function showTabsMenu(item) {
        const n = groupIndices(currentPrivate).length
        tabsMenu.popupFrom(item, item.width / 2, 0, [
            { text: n === 1 ? "Close This Tab" : "Close All " + n + " Tabs", icon: "xmark", destructive: true },
            { text: "New Tab", icon: "plus" },
            { text: "New Private Tab", icon: "lock" }
        ])
    }
    function closeGroup(priv) {
        for (let i = tabsModel.count - 1; i >= 0; --i)
            if (tabsModel.get(i).privateTab === priv)
                closeTab(i)
    }
    // Arrange By (card menu): sorts one group by title or website, keeping its slots in the list.
    function arrangeTabs(priv, byHost) {
        const slots = groupIndices(priv)
        const currentId = tabsModel.get(currentIndex).tabId
        const key = (i) => {
            const t = tabItems[i]
            return t ? (byHost ? t.host : t.displayTitle).toLowerCase() : ""
        }
        const order = slots.slice().sort((a, b) => key(a) < key(b) ? -1 : (key(a) > key(b) ? 1 : a - b))
        const ids = order.map((i) => tabsModel.get(i).tabId)
        for (let k = 0; k < slots.length; ++k) {
            let from = -1
            for (let j = 0; j < tabsModel.count; ++j)
                if (tabsModel.get(j).tabId === ids[k])
                    from = j
            if (from !== slots[k])
                tabsModel.move(from, slots[k], 1)
        }
        const items = []
        for (let m = 0; m < tabRepeater.count; ++m)
            items.push(tabRepeater.itemAt(m))
        tabItems = items
        for (let c = 0; c < tabsModel.count; ++c)
            if (tabsModel.get(c).tabId === currentId)
                currentIndex = c
    }

    // ------------------------------------------------------------------ reader
    // Appearance is shared by all tabs and kept in browser.json (`browser.reader.*`). The theme
    // follows the app's appearance until one is picked.
    readonly property int readerSize: store.settingsRevision >= 0 ? store.setting("browser.reader.size", 4) : 4
    readonly property bool readerSerif: store.settingsRevision >= 0 && store.setting("browser.reader.font", "sans") === "serif"
    readonly property string readerTheme: store.settingsRevision >= 0 ? store.setting("browser.reader.theme", KitTheme.dark ? "dark" : "light") : ""
    function setReaderTheme(t) { store.setSetting("browser.reader.theme", t) }
    function toggleReader() {
        const t = currentTab
        if (!t || !t.readerAvailable)
            return
        KitHaptics.selection()
        collapseRaw = 0
        t.setReader(!t.readerShown)
    }
    function showToast(text) { toast.show(text) }

    // ------------------------------------------------------------------ staying alive
    // No window on screen: started with --background, or the window was closed and the process
    // kept. Nothing loads meanwhile (a restored tab starts when the window first shows).
    property bool inBackground: BrowserEnv.startHidden
    // The window is about to close but stays ours: keep a picture of the page for the next cold
    // start, end private browsing, and put the pages to rest (the current one frozen as it is,
    // the others dropped until they are shown again).
    function enterBackground() {
        if (inBackground)
            return
        if (editing)
            endEditing()
        if (overviewOpen)
            hideOverview()
        if (findActive)
            findBar.close()
        const t = currentTab
        if (t && !t.isPrivate && !t.showsStart && !t.readerShown)
            BrowserEnv.saveSnapshot(t, t.url)
        else
            BrowserEnv.saveSnapshot(null, "")
        closeGroup(true)
        saveTabs()
        collapseRaw = 0
        inBackground = true
        BrowserEnv.setInBackground(true)
        Qt.callLater(_restTabs)
    }
    function _restTabs() {
        if (!inBackground)
            return
        for (let i = 0; i < tabItems.length; ++i)
            if (tabItems[i])
                tabItems[i].rest(i === currentIndex)
    }
    function leaveBackground() {
        BrowserEnv.setInBackground(false)
        inBackground = false
    }

    // ------------------------------------------------------------------ plumbing
    Timer {
        id: thumbTimer
        interval: 300
        onTriggered: if (root.overviewOpen) overview.refreshThumbnails()
    }
    BrowserStore { id: dataStore; objectName: "browserStore" }
    Component.onCompleted: {
        if (storagePath !== "")
            store.storagePath = storagePath
        else if (BrowserEnv.mock)
            store.seedMock()
        else
            store.storagePath = BrowserEnv.dataDir + "/browser.json"
        const saved = restoreTabs ? store.savedTabs() : []
        if (saved.length > 0) {
            for (const t of saved)
                tabsModel.append({ tabId: _nextId++, privateTab: false, startUrl: t.url || "",
                                   savedTitle: t.title || "", lazy: true })
            for (const u of BrowserEnv.startUrls)
                newTab(u, false, false)
            currentIndex = BrowserEnv.startUrls.length > 0 ? tabsModel.count - 1
                                                          : Math.min(store.savedCurrentTab(), tabsModel.count - 1)
        } else {
            for (const u of initialTabs)
                newTab(u, false, false)
            currentIndex = BrowserEnv.startUrls.length > 0 ? tabsModel.count - 1 : 0
        }
        _ready = true
        if (inBackground)
            BrowserEnv.setInBackground(true)
    }
    Component.onDestruction: saveTabs()

    // ------------------------------------------------------------------ find, text size, desktop site
    property bool findActive: false
    function startFind() {
        if (!currentTab || currentTab.showsStart)
            return
        if (editing)
            endEditing()
        collapseRaw = 0
        findActive = true
        findBar.open()
    }
    // Per-host text size (50-300 %) and desktop user agent, kept in browser.json settings.
    readonly property var zoomSteps: [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]
    function zoomFor(host) {
        return host !== "" && store.settingsRevision >= 0 ? Number(store.setting("browser.zoom." + host, 1)) : 1
    }
    function desktopFor(host) {
        return host !== "" && store.settingsRevision >= 0 && store.setting("browser.desktop." + host, false) === true
    }
    function stepZoom(dir) {
        const host = currentTab ? currentTab.host : ""
        if (host === "")
            return
        const z = zoomFor(host)
        let i = 0
        for (let k = 0; k < zoomSteps.length; ++k)
            if (Math.abs(zoomSteps[k] - z) < Math.abs(zoomSteps[i] - z))
                i = k
        i = Math.max(0, Math.min(zoomSteps.length - 1, i + dir))
        store.setSetting("browser.zoom." + host, zoomSteps[i])
    }
    function toggleDesktop() {
        const host = currentTab ? currentTab.host : ""
        if (host === "")
            return
        const on = !desktopFor(host)
        store.setSetting("browser.desktop." + host, on)
        showToast(on ? "Desktop website" : "Mobile website")
    }

    // ------------------------------------------------------------------ tab persistence
    property bool _ready: false
    function saveTabs() {
        if (!_ready || !restoreTabs)
            return
        const list = []
        let current = 0
        for (let i = 0; i < tabsModel.count; ++i) {
            const t = tabItems[i]
            if (!t || tabsModel.get(i).privateTab)
                continue
            if (i === currentIndex)
                current = list.length
            list.push({ url: t.showsStart ? "" : t.url, title: t.showsStart ? "" : t.pageTitle })
        }
        if (currentPrivate)
            current = Math.max(0, list.length - 1)
        store.setTabs(list, current)
    }
    Timer {
        id: saveTimer
        interval: 400
        onTriggered: root.saveTabs()
    }
    onCurrentIndexChanged: {
        if (_ready)
            saveTimer.restart()
        if (findActive)
            findBar.close()
    }
    Connections {
        target: tabsModel
        function onCountChanged() { if (root._ready) saveTimer.restart() }
    }
    // Long in the background: the frozen page goes too, only the engine stays warm.
    Connections {
        target: BrowserEnv
        function onDropPagesRequested() {
            if (!root.inBackground)
                return
            for (let i = 0; i < root.tabItems.length; ++i)
                if (root.tabItems[i])
                    root.tabItems[i].rest(false)
        }
    }
    // A second launch with a URL (forwarded over the session bus) opens it in a new tab.
    Connections {
        target: BrowserEnv
        function onOpenRequested(url) {
            if (root.overviewOpen)
                root.hideOverview()
            root.newTab(url, false, true)
        }
    }

    Loader {
        id: profileLoader
        source: BrowserEnv.engineAvailable && !BrowserEnv.mock ? "WebProfiles.qml" : ""
    }
    Connections {
        target: profileLoader.item
        ignoreUnknownSignals: true
        function onDownloadStarted(name, isPrivate) { root.showToast("Downloading " + name) }
        function onDownloadFinished(name, path, size, isPrivate) { root._downloaded(name, path, size, isPrivate) }
        function onDownloadFailed(name, isPrivate) { root.showToast("Download failed") }
    }
    function _downloaded(name, path, size, isPrivate) {
        if (!isPrivate)
            store.addDownload(name, path, size)     // private downloads never reach the library
        if (AppImageApps.isAppImage(path))
            offerInstall(name, path)
        else
            showToast("Downloaded " + name)
    }

    // ------------------------------------------------------------------ apps (AppImages)
    // A downloaded AppImage becomes an app on the Home Screen (tessera-appimage, Tessera.Kit
    // AppImageApps); one built for another kind of computer is explained instead.
    property string _installPath: ""
    function offerInstall(name, path) {
        const info = AppImageApps.info(path)
        _installPath = path
        if (info.compatible) {
            installAlert.title = "Install “" + name.replace(/\.appimage$/i, "") + "”?"
            installAlert.message = "It will be on your Home Screen like your other apps."
            installAlert.actions = [{ text: "Not Now" }, { text: "Install", bold: true }]
        } else {
            installAlert.title = "This App Can’t Run on This Phone"
            installAlert.message = info.message || "This file is not an app this phone can install."
            installAlert.actions = [{ text: "OK", bold: true }]
        }
        installAlert.present()
    }
    function _install() {
        if (_installPath === "")
            return
        if (AppImageApps.install(_installPath))
            showToast("Installing…")
        else
            showToast(AppImageApps.statusText !== "" ? AppImageApps.statusText : "Another app is being installed")
    }
    Connections {
        target: AppImageApps
        function onInstallFinished(path, ok, message, appName) {
            if (path !== root._installPath)
                return
            root.showToast(ok ? message : "Not installed: " + message)
        }
    }
    function _visited(url, title, isPrivate) {
        if (!isPrivate) {
            store.recordVisit(url, title)
            saveTimer.restart()
        }
    }

    // ------------------------------------------------------------------ bar collapse (spec 5.3)
    // Down: the bar follows the page 1:1 over 56 pt. Up: it waits for 24 pt of upward travel since
    // the last downward move, then springs back (snappy). It also comes back at the top, at the end
    // of the page and on short pages. Lifting the finger half way settles it by position and speed.
    readonly property real collapseDistance: 56
    readonly property real expandThreshold: 24
    readonly property real flingSpeed: 300            // pt/s downward that still minimises on release
    readonly property real pageScroll: currentTab ? currentTab.scrollY : 0
    readonly property bool pageDragging: currentTab ? currentTab.dragging : false
    property real _upTravel: 0
    property real _scrollVelocity: 0                   // pt/s, + = content moving up (scrolling down)
    property real _lastT: 0
    function _maxScroll() {
        return currentTab ? Math.max(0, currentTab.contentHeight - currentTab.viewportHeight) : 0
    }
    onPageScrollChanged: {
        const y = pageScroll
        const dy = y - _lastY
        const now = Date.now()
        if (now > _lastT && Math.abs(dy) > 0)
            _scrollVelocity = dy * 1000 / Math.max(8, now - _lastT)
        _lastT = now
        _lastY = y
        if (editing || overviewOpen || !currentTab)
            return
        const maxY = _maxScroll()
        if (y <= 0 || maxY < collapseDistance) {          // at the top, or a page too short to bother
            collapseRaw = 0
            _upTravel = 0
            return
        }
        if (y >= maxY - 2) {                              // the end of the page: the full bar returns
            collapseRaw = 0
            _upTravel = 0
            return
        }
        if (dy > 0) {
            _upTravel = 0
            collapseRaw = KitMotion.clamp(collapseRaw + dy / collapseDistance, 0, 1)
        } else if (dy < 0) {
            _upTravel -= dy
            if (_upTravel > expandThreshold)
                collapseRaw = 0
        }
    }
    onPageDraggingChanged: {
        if (pageDragging || editing || overviewOpen)
            return
        const v = Date.now() - _lastT > 100 ? 0 : _scrollVelocity    // the finger rested before lifting
        if (collapseRaw > 0 && collapseRaw < 1)
            collapseRaw = (v > flingSpeed || collapseRaw >= 0.5) ? 1 : 0
    }

    // ------------------------------------------------------------------ tabs
    ListModel { id: tabsModel }

    Rectangle {
        objectName: "overviewBackground"
        anchors.fill: parent
        color: overview.backgroundColor
        opacity: KitMotion.clamp(root.overviewProgress * 1.4, 0, 1)
        visible: opacity > 0.005
    }

    Item {
        id: tabLayer
        objectName: "tabLayer"
        anchors.fill: parent
        anchors.topMargin: bar.topLayout ? bar.topStripHeight : 0
        readonly property real p: KitMotion.clamp(root.overviewProgress, 0, 1.05)
        readonly property real zoomScale: 1 + (root._zoomRect.width / Math.max(1, root.width) - 1) * p
        // Reduced motion (and the software renderer, whose partial repaints leave icon trails under
        // a scaling transform): a plain cross-fade instead of the zoom.
        opacity: root.zoomTransition ? KitMotion.clamp((1 - p) / 0.15, 0, 1) : 1 - KitMotion.clamp(p, 0, 1)
        // Hidden pages still feed the GL thumbnails; the software renderer would paint their icons.
        visible: opacity > 0.005 || GraphicsInfo.api !== GraphicsInfo.Software
        transform: [
            Scale { xScale: root.zoomTransition ? tabLayer.zoomScale : 1; yScale: xScale },
            Translate { x: root.zoomTransition ? root._zoomRect.x * tabLayer.p : 0; y: root.zoomTransition ? root._zoomRect.y * tabLayer.p : 0 }
        ]
        Repeater {
            id: tabRepeater
            model: tabsModel
            delegate: BrowserTab {
                id: tabItem
                required property int index
                required property bool privateTab
                required property string startUrl
                required property string savedTitle
                required property bool lazy
                objectName: "tab" + index
                anchors.fill: parent
                // While the overview is open every tab is shown (behind it) so thumbnails can be captured.
                visible: (index === root.currentIndex || root.overviewOpen) && !root.inBackground
                z: index === root.currentIndex ? 1 : 0
                isPrivate: privateTab
                initialUrl: startUrl
                restoredTitle: savedTitle
                deferred: lazy
                zoomFactor: root.zoomFor(tabItem.host)
                desktopMode: root.desktopFor(tabItem.host)
                current: index === root.currentIndex && !root.inBackground
                profiles: profileLoader.item
                store: root.store
                bottomInset: bar.topLayout ? KitTheme.safeBottom : root.collapsedBarHeight
                topInset: bar.topLayout ? 0 : KitTheme.safeTop
                onLoadFinished: (u, t) => root._visited(u, t, tabItem.isPrivate)
                onDownloadFinished: (n, p, s) => root._downloaded(n, p, s, tabItem.isPrivate)
                onNewTabRequested: (u) => root.newTab(u, tabItem.isPrivate, true, tabItem.index + 1)
                onPermissionRequested: (req) => root.requestPermission(req, tabItem.isPrivate)
                onExternalUrlRequested: (u) => root.openExternal(u)
                readerTheme: root.readerTheme
                readerSerif: root.readerSerif
                readerSize: root.readerSize
            }
            onItemAdded: (index, item) => {
                const a = root.tabItems.slice()
                a.splice(index, 0, item)
                root.tabItems = a
            }
            onItemRemoved: (index, item) => {
                const a = root.tabItems.slice()
                a.splice(index, 1)
                root.tabItems = a
            }
        }
    }

    // ------------------------------------------------------------------ typing
    SuggestionList {
        id: suggestions
        objectName: "suggestions"
        // Bottom layouts: ends at the capsule's top edge and grows upward; top layout: hangs below
        // the field.
        width: parent.width
        y: bar.topLayout ? bar.topStripHeight : 0
        height: bar.topLayout ? parent.height - y : bar.y + bar.topPad
        fromTop: bar.topLayout
        store: root.store
        query: root.typed ? bar.text : ""
        isPrivate: root.currentPrivate
        opacity: bar.editMix
        visible: opacity > 0.01
        onChosen: (u) => { root.endEditing(); if (root.currentTab) root.currentTab.load(u) }
        onSearched: (t) => { root.endEditing(); root.openUrl(t) }
    }

    AddressBar {
        id: bar
        objectName: "addressBar"
        anchors.bottom: parent.bottom
        width: parent.width
        height: topLayout ? parent.height : implicitHeight
        tab: root.currentTab
        layout: root.barLayout
        isPrivate: root.currentPrivate
        collapse: root.collapse
        editing: root.editing
        tabCount: root.tabCount
        readonly property int prevIndex: root.neighbor(-1)
        readonly property int nextIndex: root.neighbor(1)
        hasPrev: prevIndex >= 0
        hasNext: nextIndex >= 0
        prevHost: prevIndex >= 0 && root.tabItems[prevIndex] ? root.tabItems[prevIndex].host : ""
        nextHost: nextIndex >= 0 && root.tabItems[nextIndex] ? root.tabItems[nextIndex].host : ""

        onEditRequested: root.beginEditing()
        onEditCancelled: root.endEditing()
        onTextEdited: root.typed = true
        onSubmitted: (t) => { root.endEditing(); root.openUrl(t) }
        onExpandRequested: root.collapseRaw = 0
        onBackClicked: if (root.currentTab) root.currentTab.goBack()
        onForwardClicked: if (root.currentTab) root.currentTab.goForward()
        onReloadClicked: {
            if (!root.currentTab)
                return
            if (root.currentTab.loading)
                root.currentTab.stop()
            else
                root.currentTab.reload()
        }
        onReaderClicked: root.toggleReader()
        onShareClicked: pageMenu.present("medium")
        onLibraryClicked: library.show(library.section)
        onTabsClicked: root.showOverview()
        onMoreClicked: pageMenu.present("medium")
        onSwipedUp: root.showOverview()
        onTabsLongPressed: (item) => root.showTabsMenu(item)
        onHistoryLongPressed: (item, dir) => root.showHistoryMenu(item, dir)
        opacity: (1 - KitMotion.clamp(root.overviewProgress * 2, 0, 1)) * (1 - findBar.opacity)
        enabled: !root.overviewOpen && !root.findActive
        onSwiped: (dir) => {
            if (dir < 0) {
                root.selectTab(prevIndex)
            } else if (nextIndex >= 0) {
                root.selectTab(nextIndex)
            } else {
                root.newTab("", root.currentPrivate, true)
            }
        }
        onPillLongPressed: (x, y) => pillMenu.popupAt(x, bar.y + y,
            [{ text: "Copy Link", icon: "copy" },
             { text: "Share", icon: "share" },
             { text: store.isBookmarked(root.currentTab ? root.currentTab.url : "") ? "Remove Bookmark" : "Add Bookmark", icon: "star" }])
    }

    // ------------------------------------------------------------------ overview
    property real overviewProgress: _overviewOpen ? 1 : 0
    Behavior on overviewProgress { KitSpringBehavior { preset: KitMotion.smooth } }

    TabOverview {
        id: overview
        objectName: "tabOverview"
        anchors.fill: parent
        tabsModel: tabsModel
        tabItems: root.tabItems
        currentIndex: root.currentIndex
        progress: root.overviewProgress
        zoom: root.zoomTransition
        onSelected: (i) => { root.selectTab(i); root.hideOverview() }
        onDoneLongPressed: (item) => root.showTabsMenu(item)
        onCloseTab: (i) => root.closeTab(i)
        onNewTab: (priv) => { root.newTab("", priv, true); root.hideOverview() }
        onGroupSelected: (priv) => overview.privateGroup = priv
        onCardLongPressed: (i, card, x, y) => {
            cardMenu.target = i
            cardMenu.popupFrom(card, x, y, [
                { text: "Copy Link", icon: "copy" },
                { text: "Close Other Tabs", icon: "xmark" },
                { text: "Arrange Tabs by Title", icon: "list" },
                { text: "Arrange Tabs by Website", icon: "globe" },
                { text: "Close Tab", icon: "trash", destructive: true }
            ])
        }
        onDone: {
            if (overview.privateGroup !== root.currentPrivate) {
                const g = root.groupIndices(overview.privateGroup)
                if (g.length > 0)
                    root.selectTab(g[g.length - 1])
            }
            root.hideOverview()
        }
    }

    Toast {
        id: toast
        objectName: "toastHost"
        anchors.horizontalCenter: parent.horizontalCenter
        y: KitTheme.spacing.s
    }

    // ------------------------------------------------------------------ menus and sheets
    ContextMenu {
        id: pillMenu
        objectName: "pillMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const t = root.currentTab
            if (!t)
                return
            if (i === 0) {
                BrowserEnv.copyText(t.url)
                root.showToast("Link copied")
            } else if (i === 1) {
                pageMenu.present("medium")
            } else {
                const on = store.toggleBookmark(t.url, t.displayTitle)
                root.showToast(on ? "Bookmark added" : "Bookmark removed")
            }
        }
    }

    // Long press on a card in the tab overview (spec 5.5).
    ContextMenu {
        id: cardMenu
        objectName: "cardMenu"
        anchors.fill: parent
        property int target: -1
        onTriggered: (i) => {
            const t = cardMenu.target
            if (t < 0 || t >= root.tabsModel.count)
                return
            if (i === 0) {
                const item = root.tabItems[t]
                BrowserEnv.copyText(item ? item.url : "")
                root.showToast("Link copied")
            } else if (i === 1) {
                root.closeOtherTabs(t)
            } else if (i === 2 || i === 3) {
                root.arrangeTabs(root.tabsModel.get(t).privateTab, i === 3)
            } else {
                root.closeTab(t)
            }
        }
    }

    ContextMenu {
        id: historyMenu
        objectName: "historyMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const e = root._historyRows[i]
            if (e && root.currentTab)
                root.currentTab.goBackOrForward(e.offset)
        }
    }
    ContextMenu {
        id: tabsMenu
        objectName: "tabsMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            if (i === 0) {
                const n = root.groupIndices(root.currentPrivate).length
                if (n > 1) {
                    closeAllAlert.title = "Close All " + n + " Tabs?"
                    closeAllAlert.present()
                } else {
                    root.closeTab(root.currentIndex)
                }
            } else {
                root.newTab("", i === 2, true)
                root.hideOverview()
            }
        }
    }
    Alert {
        id: closeAllAlert
        objectName: "closeAllAlert"
        message: "Closed tabs cannot be reopened from this list."
        anchors.fill: parent
        actions: [{ text: "Cancel" }, { text: "Close All", destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) root.closeGroup(root.currentPrivate) }
    }

    LibrarySheet {
        id: library
        objectName: "librarySheet"
        anchors.fill: parent
        store: root.store
        onOpenUrl: (u, n) => {
            if (n || !root.currentTab)
                root.newTab(u, root.currentPrivate, true)
            else
                root.currentTab.load(u)
        }
        onInfo: (t) => root.showToast(t)
        onInstallRequested: (n, p) => root.offerInstall(n, p)
        onOpenPrivate: (u) => root.newTab(u, true, true)
        onClearWebsiteData: if (profileLoader.item) profileLoader.item.clearWebsiteData()
    }

    PageMenu {
        id: pageMenu
        objectName: "pageMenu"
        anchors.fill: parent
        store: root.store
        pageUrl: root.currentTab ? root.currentTab.url : ""
        pageTitle: root.currentTab ? root.currentTab.displayTitle : ""
        onInfo: (t) => root.showToast(t)
        readerAvailable: root.currentTab ? root.currentTab.readerAvailable : false
        readerShown: root.currentTab ? root.currentTab.readerShown : false
        onReaderRequested: root.toggleReader()
        onReaderAppearanceRequested: readerLook.present("medium")
        onNewTabRequested: (u) => root.newTab(u, root.currentPrivate, true)
        onSendRequested: root.showToast("Nearby share is not available yet")
        compact: root.barLayout === "compact"
        barLayout: root.barLayout
        tabCount: root.tabCount
        canGoForward: root.currentTab ? root.currentTab.canGoForward : false
        onForwardRequested: if (root.currentTab) root.currentTab.goForward()
        onNewPrivateTabRequested: root.newTab("", true, true)
        onTabsRequested: root.showOverview()
        onLibraryRequested: (section) => library.show(section)
        onLayoutChosen: (l) => root.setBarLayout(l)
        readonly property real zoom: root.currentTab ? root.zoomFor(root.currentTab.host) : 1
        zoomPercent: Math.round(zoom * 100)
        canZoomOut: zoom > root.zoomSteps[0]
        canZoomIn: zoom < root.zoomSteps[root.zoomSteps.length - 1]
        desktopMode: root.currentTab ? root.desktopFor(root.currentTab.host) : false
        onFindRequested: root.startFind()
        onZoomStep: (dir) => root.stepZoom(dir)
        onDesktopToggled: root.toggleDesktop()
    }

    // Find on page: replaces the address bar while active (spec 5.9).
    FindBar {
        id: findBar
        objectName: "findBar"
        anchors.bottom: parent.bottom
        width: parent.width
        tab: root.currentTab
        active: root.findActive
        onDone: root.findActive = false
    }

    ReaderAppearance {
        id: readerLook
        objectName: "readerAppearance"
        anchors.fill: parent
        sizeIndex: root.readerSize
        serif: root.readerSerif
        theme: root.readerTheme
        themes: root.currentTab ? root.currentTab.readerView.themes : ({})
        onSizeChosen: (i) => root.store.setSetting("browser.reader.size", Math.max(0, Math.min(11, i)))
        onSerifChosen: (on) => root.store.setSetting("browser.reader.font", on ? "serif" : "sans")
        onThemeChosen: (t) => root.store.setSetting("browser.reader.theme", t)
    }

    Alert {
        id: installAlert
        objectName: "installAlert"
        anchors.fill: parent
        onTriggered: (i) => { if (i === 1) root._install() }
    }

    Alert {
        id: permissionAlert
        objectName: "permissionAlert"
        anchors.fill: parent
        actions: [{ text: "Don't Allow" }, { text: "Allow", bold: true }]
        onTriggered: (i) => root._answerPermission(i === 1)
    }
}
