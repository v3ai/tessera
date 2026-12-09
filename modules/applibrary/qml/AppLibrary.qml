// AppLibrary — the page after the last home page: search field, automatic
// category cards (2x2 clusters) and, while searching, an alphabetical list with
// an A-Z scrubber. Embedded by the home screen; see ../README.md.
import QtQuick
import Tessera.Core
import "Library.js" as Lib

Item {
    id: root
    // Emitted when the user picks an app (the library also calls AppModel.launch()).
    signal launchRequested(string appId)

    // [{id, title, apps: [{appId, name, ...}], launchOnly}] in display order.
    readonly property var cards: _cards
    // All apps sorted A-Z (what the list shows without a query).
    readonly property var sortedApps: _sorted
    // Search mode (field focused or query typed): the alphabetical list is shown.
    property bool searching: false
    readonly property string query: searchField.text
    // Id of the open category folder, "" when none.
    readonly property string openFolderId: folder.opened ? _folderId : ""
    readonly property real searchProgress: searchSpring.value
    readonly property real folderProgress: folder.progress
    // App ids launched from here, newest first (pads Suggestions).
    property var recents: []
    // Launch history of the last 14 days, {appId: [ms]} (every surface: AppModel.launched).
    // Orders Suggestions, the category cards and the apps inside them; persisted in
    // SettingsStore "applibrary.launches" (memory only in ephemeral sessions).
    // Stored as a JSON string: a JS object handed to SettingsStore.setValue arrives as null
    // (docs/core-requests/applibrary.md).
    readonly property string historyKey: "applibrary.launches"
    property var history: _loadHistory()
    function _loadHistory(): var {
        try { return JSON.parse(SettingsStore.value(historyKey, "{}")) || ({}) } catch (e) { return ({}) }
    }
    // A launch only updates the history in memory and marks the library dirty: the settings
    // file is written `historyWriteDelay` ms later (or when the screen turns off, or the library
    // goes away), and the cards are updated in place once the shell is idle or the library is
    // about to be shown (see _schedule), never during the launch animation.
    property int historyWriteDelay: 5000
    property bool _historyDirty: false
    function recordLaunch(appId: var): void {
        history = Lib.recordLaunch(history, appId, Clock.now.getTime())
        _historyDirty = true
        historyWriteTimer.restart()
        _schedule()
    }
    // Write the pending launch history now.
    function flushHistory(): void {
        if (!_historyDirty) return
        _historyDirty = false
        historyWriteTimer.stop()
        SettingsStore.setValue(historyKey, JSON.stringify(history), true)
    }
    function clearHistory(): void {
        const had = Object.keys(history).length > 0
        historyWriteTimer.stop(); _historyDirty = false
        history = ({})
        SettingsStore.remove(historyKey)
        if (had) _rebuild()
    }
    Timer { id: historyWriteTimer; interval: root.historyWriteDelay; onTriggered: root.flushHistory() }
    Component.onDestruction: flushHistory()
    // The home pager holds the finger (a sideways swipe out of the library): the cards and the
    // list stop scrolling and drop a drag they may have begun. Without this a list that had
    // started to drag never saw the finger lift (the pager took it), stayed `dragging` and ate
    // the next swipe.
    property bool scrollLocked: false
    // The finger that is down (or just lifted) caught the home pager while the library was still
    // sliding: it stopped the page, so its tap opens nothing (a "stop" tap, motion spec 3.4).
    // Set by the home screen for that stroke and cleared at the next one.
    property bool stopTap: false
    // Keep the glass ready while the library is hidden: the wallpaper blur stays alive and every
    // card keeps its glass patch, so showing the library (the first frame of a swipe towards
    // it) builds nothing. Without it each show re-created the capture, the blur and one patch
    // with its mask layer per card. Costs the blurred wallpaper copy (1 px per point) in memory.
    property bool keepReady: false
    // Pull the cards down this far (and let go) to enter list mode (spec 10.2).
    readonly property real pullToList: 60

    // Layout / motion constants.
    readonly property real searchBarHeight: 36
    readonly property real clearButtonWidth: 32
    readonly property real cardInset: 27.5
    readonly property real cardColumnGap: 22
    readonly property real cardRowGap: 12

    property var _apps: []
    property var _cards: []
    property string _appsSignature: ""
    // The card set (cards, or the apps inside them, or a title) changed, not just an order: what
    // is drawn is stale (the home screen draws the library once more ahead of time).
    signal cardSetChanged()
    readonly property alias cardModel: cardModel
    LibraryCardModel {
        id: cardModel
        onContentChanged: root.cardSetChanged()
    }
    property var _sorted: []
    property string _folderId: ""

    function openFolder(cardId: var, fromItem: var): void {
        if (stopTap) return
        const card = _cards.find(c => c.id === cardId)
        if (!card)
            return
        _folderId = cardId
        folder.title = card.title
        folder.apps = card.apps
        const from = fromItem || null
        folder.origin = from ? root.mapFromItem(from, from.width / 2, from.height / 2)
                             : Qt.point(width / 2, height / 2)
        folder.opened = true
        Haptics.impact(0)
    }
    function closeFolder(): void { folder.opened = false }

    function beginSearch(): void {
        if (stopTap) return
        searching = true
        searchField.forceActiveFocus()
    }
    function endSearch(): void {
        searchField.text = ""
        searchField.focus = false
        searching = false
    }

    // Launch with the origin contract: icon rect + id before AppModel.launch().
    function launch(appId: var, iconItem: var): var {
        if (stopTap) return                                // the tap only stopped the sliding page
        if (ShellState.launchingAppId === appId) return   // already launching: ignore repeated taps
        ShellState.launchOrigin = iconItem ? iconItem.mapToItem(null, 0, 0, iconItem.width, iconItem.height)
                                           : Qt.rect(0, 0, 0, 0)
        ShellState.launchingAppId = appId
        launchRequested(appId)
        AppModel.launch(appId)
        // Leave the library at its base state for when the user comes back.
        closeFolder()
        endSearch()
        root.recents = [appId].concat(root.recents.filter(r => r !== appId)).slice(0, 8)
        _schedule()
    }

    // ---- long-press menu
    readonly property bool menuOpen: menu.open
    readonly property string menuAppId: menu.open ? menu.appId : ""
    property Item _menuIcon: null
    // True when the app has a place on the Home Screen (a page, a folder or the dock). Without a
    // home screen nothing can be added, so the action is hidden as well.
    function isOnHome(appId: var): var {
        const home = Registry.object("homescreen")
        if (!home || !home.layoutModel) return true
        return home.layoutModel.find("app:" + appId) !== null
    }
    function showMenu(appId: var, iconItem: var): void {
        const rows = [{ id: "open", label: qsTr("Open"), icon: "go-next-symbolic" }]
        if (!isOnHome(appId))
            rows.push({ id: "addToHome", label: qsTr("Add to Home Screen"), icon: "list-add-symbolic" })
        _menuIcon = iconItem || null
        menu.appId = appId
        menu.itemRect = iconItem ? iconItem.mapToItem(root, 0, 0, iconItem.width, iconItem.height)
                                 : Qt.rect(width / 2, height / 2, 0, 0)
        menu.rows = rows
        Haptics.impact(Haptics.Medium)
        menu.open = true
    }
    function closeMenu(): void { menu.open = false }
    function addToHome(appId: var): var {
        const home = Registry.object("homescreen")
        if (!home || !home.layoutModel) return false
        const ok = home.addApp(appId, Math.max(0, home.layoutModel.pageCount - 1))
        if (ok) Haptics.notification(Haptics.Success)
        return ok
    }
    // ---- drag out to a home page (hold, then move): the home screen takes the app under the finger
    readonly property bool draggingOut: _dragOut
    property bool _dragOut: false
    property bool _resetAfterDrag: false
    function beginDragOut(appId: var, scenePoint: var): var {
        menu.open = false
        const home = Registry.object("homescreen")
        if (!home || typeof home.beginExternalDrag !== "function") return false
        _dragOut = true                     // before the call: it pages away and closes the library
        if (home.beginExternalDrag("app", appId, scenePoint) === false) {
            _dragOut = false
            if (_resetAfterDrag) { _resetAfterDrag = false; closeFolder(); endSearch() }
        }
        return _dragOut
    }
    function moveDragOut(scenePoint: var): void {
        const home = Registry.object("homescreen")
        if (_dragOut && home) home.moveExternalDrag(scenePoint)
    }
    function endDragOut(): void {
        if (!_dragOut) return
        _dragOut = false
        const home = Registry.object("homescreen")
        if (home) home.endExternalDrag()
        if (_resetAfterDrag) { _resetAfterDrag = false; closeFolder(); endSearch() }
    }

    function _menuAction(actionId: var): void {
        const appId = menu.appId
        const icon = _menuIcon
        menu.open = false
        if (actionId === "open") launch(appId, icon)
        else if (actionId === "addToHome") addToHome(appId)
    }

    // Update the cards later: when the library is shown (or about to be) or the shell is idle
    // (no launch animation, no app in front, no gesture, no scrolling). The model updates in
    // place (moves, changed apps) so this is cheap, but not free, and a launch animation is the
    // wrong moment for it.
    property bool _dirty: false
    property int _deferred: 0
    readonly property bool _idle: ShellState.launchingAppId === "" && !ShellState.appVisible
                                  && ShellState.activeGesture === "" && !cardsFlick.moving
    // The library is on screen (appLibraryOpen stays true while an app launches from it).
    readonly property bool _shown: ShellState.appLibraryOpen && !ShellState.appVisible
                                   && ShellState.launchingAppId === ""
    function _schedule(): void {
        _dirty = true
        _deferred = 0
        if (_shown || (_idle && !applyTimer.running)) applyTimer.restart()
        else if (!applyTimer.running) applyTimer.start()
    }
    Timer {
        id: applyTimer
        interval: 250
        repeat: true
        running: root._dirty
        onTriggered: {
            // 40 x 250 ms = 10 s: apply anyway rather than show stale cards for ever
            if (root._idle || root._shown || ++root._deferred > 40) {
                root._dirty = false
                root._rebuild()
            }
        }
    }
    Connections {
        target: ShellState
        function onAppLibraryOpenChanged() { if (ShellState.appLibraryOpen && root._dirty) { root._dirty = false; root._rebuild() } }
        function onScreenOnChanged() { if (!ShellState.screenOn) root.flushHistory() }
    }

    function _rebuild(): void {
        _dirty = false
        const apps = []
        for (let i = 0; i < AppModel.count; ++i)
            apps.push(AppModel.get(i))
        _apps = apps
        // The alphabetical list only changes with the installed apps, not with launches.
        const sig = apps.map(a => a.appId + "\u0001" + a.name).join("\u0002")
        const appsChanged = sig !== _appsSignature
        _appsSignature = sig
        if (appsChanged)
            _sorted = Lib.sortedByName(apps)
        _cards = Lib.buildCards(apps, recents, history, Clock.now.getTime())
        cardModel.setCards(_cards)
        if (appsChanged)
            _updateRows()
    }
    function _updateRows(): void {
        let rows = _sorted
        const q = searchField.text.trim()
        if (q.length > 0) {
            const hits = {}
            AppModel.search(q, 200).forEach(h => { hits[h.appId] = true })
            rows = rows.filter(r => hits[r.appId])
        }
        alpha.rows = rows
    }

    Component.onCompleted: _rebuild()
    Connections {
        target: AppModel
        function onModelReset() { root._schedule() }
        function onCountChanged() { root._schedule() }
        function onLaunched(appId) { root.recordLaunch(appId) }
    }
    Connections {
        target: ShellState
        function onAppLibraryOpenChanged() {
            if (!ShellState.appLibraryOpen) {
                // a drag-out holds the finger in a folder or list row: reset once it ends
                if (root._dragOut) { root._resetAfterDrag = true; return }
                root.closeFolder()
                root.endSearch()
            }
        }
    }
    onSearchingChanged: {
        if (searching)
            alpha.list.positionViewAtBeginning()
        searchSpring.animateTo(searching ? 1 : 0)
    }

    SpringValue { id: searchSpring; preset: Motion.smooth }

    // One blur of the wallpaper for every glass of the library (cards, search bar,
    // search layer, folder, menu): scrolling and paging then cost no offscreen pass.
    MaterialBackdrop {
        id: libraryBackdrop
        source: Backdrops.wallpaper
        active: root.visible || root.keepReady
        blur: Theme.materials.thin.blur
        secondBlur: Theme.materials.overlay.blur
    }
    readonly property Item sharedBackdrop: libraryBackdrop

    // ---------------------------------------------------------------- cards
    Flickable {
        id: cardsFlick
        objectName: "cardsFlick"
        anchors {
            fill: parent
            topMargin: searchBar.y + searchBar.height + Theme.spacing.s
        }
        clip: true
        contentWidth: width
        contentHeight: grid.height + Theme.safeArea.bottom + Theme.spacing.xxxl
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick      // sideways strokes belong to the home pager
        opacity: 1 - Motion.clamp(searchSpring.value * 1.5, 0, 1)
        visible: opacity > 0.01
        interactive: !root.searching && !folder.opened && !root.scrollLocked
        onDragEnded: if (contentY <= -root.pullToList) root.beginSearch()

        Grid {
            id: grid
            objectName: "cardGrid"
            // spec 10.2: 158 pt cards at x 27.5 / 207.5 (the small widget size), rows 158 + label + 12
            x: root.cardInset
            y: Theme.spacing.s
            columns: 2
            columnSpacing: root.cardColumnGap
            rowSpacing: root.cardRowGap
            readonly property real cardWidth: (cardsFlick.width - 2 * root.cardInset - columnSpacing) / 2
            Repeater {
                id: cardRepeater
                objectName: "cardRepeater"
                model: cardModel
                delegate: CategoryCard {
                    required cardId
                    required title
                    required apps
                    required launchOnly
                    objectName: "card_" + cardId
                    width: grid.cardWidth
                    height: implicitHeight
                    sharedBackdrop: libraryBackdrop
                    onAppActivated: (id, item) => root.launch(id, item)
                    onAppHeld: (id, item) => root.showMenu(id, item)
                    onAppDragStarted: (id, p) => root.beginDragOut(id, p)
                    onAppDragMoved: (p) => root.moveDragOut(p)
                    onAppDragEnded: root.endDragOut()
                    onFolderRequested: (cid, item) => root.openFolder(cid, item)
                }
            }
        }
    }

    // Scroll hint: while cards are cut off by the bottom edge, a soft shade says the
    // view scrolls. Its strength follows the hidden height (full from one fade-height
    // up), so it is absent when everything fits and fades out as the end comes in.
    readonly property real scrollHintHeight: 2 * Theme.spacing.xxxl
    readonly property real hiddenBelow: cardsFlick.contentY + cardsFlick.height - (grid.y + grid.height)
    // Only where the visible card area holds fewer than three full rows (card, label and
    // the gaps between): there the cut-off row is the main thing on screen. Taller areas
    // already show enough rows to read as a scrolling list.
    readonly property real cardRowHeight: cardRepeater.count > 0 && cardRepeater.itemAt(0) ? cardRepeater.itemAt(0).height : 0
    readonly property bool shortArea: cardRowHeight > 0
        && cardsFlick.height - grid.y < 3 * cardRowHeight + 2 * cardRowGap
    readonly property real scrollHintAmount: shortArea ? Motion.clamp(-hiddenBelow / scrollHintHeight, 0, 1) : 0
    Rectangle {
        objectName: "scrollHint"
        anchors { left: cardsFlick.left; right: cardsFlick.right; bottom: cardsFlick.bottom }
        height: root.scrollHintHeight
        opacity: root.scrollHintAmount * cardsFlick.opacity
        visible: opacity > 0.01
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, Theme.dark ? 0.35 : 0.22) }
        }
    }

    // ---------------------------------------------------------------- search layer
    Item {
        id: searchLayer
        anchors.fill: parent
        visible: searchSpring.value > 0.01
        opacity: Motion.clamp(searchSpring.value, 0, 1)

        Material {
            anchors.fill: parent
            backdrop: libraryBackdrop
            kind: "overlay"
            radius: 0
        }
        Rectangle {
            anchors.fill: parent
            color: Theme.background
            opacity: 0.72
            MouseArea { anchors.fill: parent; enabled: root.searching }   // keep taps off the cards below
        }
        AlphaList {
            id: alpha
            objectName: "alphaListView"
            anchors {
                fill: parent
                topMargin: searchBar.y + searchBar.height + Theme.spacing.s
            }
            showScrubber: root.query.trim().length === 0
            onAppActivated: (id, item) => root.launch(id, item)
            onAppHeld: (id, item) => root.showMenu(id, item)
            onAppDragStarted: (id, p) => root.beginDragOut(id, p)
            onAppDragMoved: (p) => root.moveDragOut(p)
            onAppDragEnded: root.endDragOut()
        }
        Binding { target: alpha.list; property: "interactive"; value: !root.scrollLocked }
        ShellText {
            objectName: "noResults"
            visible: root.query.trim().length > 0 && alpha.rows.length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: searchBar.y + searchBar.height + 80
            text: qsTr("No results")
            font: Theme.title3
            color: Theme.secondaryLabel
        }
    }

    // ---------------------------------------------------------------- search bar
    Item {
        id: searchBar
        objectName: "searchBar"
        x: Theme.margin
        y: Theme.safeArea.top + Theme.spacing.s       // 52..88 on the reference screen
        width: parent.width - 2 * Theme.margin
        height: searchBarHeight

        readonly property real p: Motion.clamp(searchSpring.value, 0, 1)
        function mixColor(a: var, b: var, t: var): var { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t) }
        readonly property color textColor: mixColor(Theme.onWallpaper, Theme.label, p)
        readonly property color hintColor: mixColor(Theme.onWallpaperSecondary, Theme.secondaryLabel, p)

        Item {
            id: field
            width: parent.width - (cancel.width + Theme.spacing.m) * searchBar.p
            height: parent.height

            Material {
                anchors.fill: parent
                backdrop: libraryBackdrop
                kind: "thin"
                radius: Theme.radius.medium - 2
                opacity: 1 - searchBar.p
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.medium - 2
                color: Theme.secondaryFill
                opacity: searchBar.p
            }
            Icon {
                id: glass
                objectName: "searchGlyph"
                x: Theme.spacing.m
                anchors.verticalCenter: parent.verticalCenter
                name: "system-search-symbolic"
                size: 16
                color: searchBar.hintColor
            }
            ShellText {
                id: hint
                anchors.left: glass.right
                anchors.leftMargin: Theme.spacing.s
                anchors.verticalCenter: parent.verticalCenter
                visible: searchField.text.length === 0
                text: qsTr("Search apps")
                font: Theme.body
                color: searchBar.hintColor
            }
            TextInput {
                id: searchField
                objectName: "searchField"
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("Search apps")
                anchors {
                    left: glass.right
                    leftMargin: Theme.spacing.s
                    right: clear.left
                    rightMargin: Theme.spacing.xs
                    verticalCenter: parent.verticalCenter
                }
                font: Theme.body
                color: searchBar.textColor
                selectionColor: Theme.accent
                clip: true
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                onActiveFocusChanged: if (activeFocus && !root.searching) root.searching = true
                onTextChanged: root._updateRows()
                Keys.onEscapePressed: root.endSearch()
            }
            // Tapping anywhere on the bar starts searching.
            TapHandler {
                objectName: "searchTap"
                onTapped: root.beginSearch()
            }
            Item {
                id: clear
                objectName: "clearButton"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: searchField.text.length > 0 ? root.clearButtonWidth : 4
                height: parent.height
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Clear text")
                Accessible.ignored: searchField.text.length === 0
                Accessible.onPressAction: searchField.text = ""
                Icon {
                    visible: searchField.text.length > 0
                    anchors.centerIn: parent
                    name: "edit-clear-symbolic"
                    size: 16
                    color: searchBar.hintColor
                }
                TapHandler {
                    enabled: searchField.text.length > 0
                    onTapped: searchField.text = ""
                }
            }
        }
        ShellText {
            id: cancel
            objectName: "cancelButton"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Cancel")
            font: Theme.body
            color: Theme.accent
            opacity: searchBar.p
            visible: searchBar.p > 0.01
            width: implicitWidth
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Cancel")
            Accessible.onPressAction: root.endSearch()
            TapHandler { onTapped: root.endSearch() }
        }
    }

    // ---------------------------------------------------------------- folder
    CategoryFolder {
        id: folder
        objectName: "categoryFolder"
        anchors.fill: parent
        sharedBackdrop: libraryBackdrop
        onAppActivated: (id, item) => root.launch(id, item)
        onAppHeld: (id, item) => root.showMenu(id, item)
        onAppDragStarted: (id, p) => root.beginDragOut(id, p)
        onAppDragMoved: (p) => root.moveDragOut(p)
        onAppDragEnded: root.endDragOut()
        onCloseRequested: root.closeFolder()
    }

    // ---------------------------------------------------------------- long-press menu
    LibraryMenu {
        id: menu
        objectName: "libraryMenu"
        anchors.fill: parent
        z: 50
        sharedBackdrop: libraryBackdrop
        onDismissed: open = false
        onTriggered: (actionId) => root._menuAction(actionId)
    }
    Connections {
        target: ShellState
        function onAppVisibleChanged() { menu.open = false }
        function onLockedChanged() { menu.open = false }
        function onAppLibraryOpenChanged() { if (!ShellState.appLibraryOpen) menu.open = false }
    }
}
