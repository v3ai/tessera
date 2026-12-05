// HomeLayoutModel - the persisted layout of the home screen (pages, dock, folders, widgets).
// Wraps HomeLayout.js with load/save and keeps the layout in step with the installed apps:
// new apps are appended, uninstalled apps are dropped. Every mutator commits a new
// `layout` value and schedules a save to filePath (~/.config/tessera/homescreen.json).
import QtQuick
import Tessera.Core
import Tessera.AppLibrary
import "HomeLayout.js" as L

QtObject {
    id: root

    // Persistence is off in ephemeral sessions (tests, screenshots); tests that exercise it
    // set both properties.
    property bool persist: !Session.ephemeral
    property string filePath: Session.configDir + "/homescreen.json"
    // Current layout (plain JSON, see HomeLayout.js). Replaced, never mutated in place.
    property var layout: L.empty()
    readonly property int pageCount: layout.pages.length
    readonly property int saveDelay: 250

    signal committed()

    property LayoutFile _file: LayoutFile { path: root.filePath }
    property Timer _saveTimer: Timer {
        interval: root.saveDelay
        onTriggered: root.flush()
    }
    property bool _dirty: false

    function installed() {
        const out = []
        for (let i = 0; i < AppModel.count; ++i) {
            const a = AppModel.get(i)
            out.push({ appId: a.appId, name: a.name, genericName: a.genericName,
                       categories: a.categories, keywords: a.keywords })
        }
        return out
    }
    function installedIds() { return installed().map(a => a.appId) }

    // Rows per page on this screen (Theme.grid.rows). The packer is shared, so it is set before any
    // layout is read; a layout saved on a taller screen is re-flowed by reconcile (normalize).
    readonly property int rows: Theme.grid.rows
    onRowsChanged: { L.setRows(rows); if (_ready) reconcile() }
    property bool _ready: false

    function load() {
        L.setRows(rows)
        let stored = null
        if (persist) {
            const text = _file.load()
            if (text.length > 0) {
                try {
                    const parsed = JSON.parse(text)
                    if (parsed && Array.isArray(parsed.pages) && Array.isArray(parsed.dock))
                        stored = parsed
                } catch (e) {
                    console.warn("homescreen: ignoring unreadable layout file")
                }
            }
        }
        if (stored) {
            if (!Array.isArray(stored.hidden)) stored.hidden = []
            if (!stored.nextId) stored.nextId = 1
            if (!Array.isArray(stored.today)) stored.today = L.defaultToday()
            layout = L.reconcile(stored, installedIds(), LiveSettings.newAppsToHome)
        } else {
            layout = L.defaultLayout(installed())
        }
        _dirty = false
        committed()
    }

    // Apps were installed/removed: keep the layout in step.
    function reconcile() {
        const next = L.reconcile(layout, installedIds(), LiveSettings.newAppsToHome)
        if (JSON.stringify(next) !== JSON.stringify(layout))
            commit(next)
    }

    function commit(next) {
        layout = next
        _dirty = true
        if (persist)
            _saveTimer.restart()
        committed()
    }
    function flush() {
        _saveTimer.stop()
        if (persist && _dirty)
            _file.save(JSON.stringify(layout, null, 1))
        _dirty = false
    }

    // ---- queries
    function slots(l) { return L.slots(l === undefined ? layout : l) }
    function find(id) { return L.find(layout, id) }
    function item(id) { return L.itemById(layout, id) }
    function folderApps(folderId) {
        const f = L.find(layout, folderId)
        return f && f.where === "page" ? layout.pages[f.page][f.index].apps : []
    }
    function pageOf(id) {
        const f = L.find(layout, id)
        return f && f.where !== "dock" ? f.page : -1
    }
    function appIds() { return L.allAppIds(layout) }
    function hidden() { return layout.hidden }

    // ---- mutators (each commits)
    function move(id, page, index) { commit(L.move(layout, id, page, index)) }
    function moveToDock(id, index) { commit(L.moveToDock(layout, id, index)) }
    // Default folder name: the App Library category the two apps share, else the target's, else "Folder".
    function folderNameFor(targetId, draggedId) {
        const t = L.itemById(layout, targetId), d = L.itemById(layout, draggedId)
        return AppCategories.folderName(d && d.appId ? AppModel.app(d.appId).categories : [],
                                        t && t.appId ? AppModel.app(t.appId).categories : [])
    }
    function createFolder(targetId, draggedId) { commit(L.createFolder(layout, targetId, draggedId, folderNameFor(targetId, draggedId))) }
    function resizeWidget(id, size) { commit(L.resizeWidget(layout, id, size)) }
    // Today page widgets (layout.today)
    function todayItems() { return layout.today || [] }
    function addTodayWidget(widget, size) { commit(L.addTodayWidget(layout, widget, size)) }
    function removeToday(id) { commit(L.removeToday(layout, id)) }
    function moveToday(id, index) { commit(L.moveToday(layout, id, index)) }
    function addToFolder(folderId, draggedId) { commit(L.addToFolder(layout, folderId, draggedId)) }
    function reorderInFolder(folderId, appId, index) { commit(L.reorderInFolder(layout, folderId, appId, index)) }
    function renameFolder(folderId, name) { commit(L.renameFolder(layout, folderId, name)) }
    function remove(id) { commit(L.remove(layout, id)) }
    // Put a removed (hidden) or unplaced installed app back on `page`. Returns false if not installed.
    function unhide(appId, page) {
        if (installedIds().indexOf(appId) < 0) return false
        const next = L.unhide(layout, appId, page)
        if (next !== layout) commit(next)
        return true
    }
    function addWidget(widget, size, page) { commit(L.addWidget(layout, widget, size, page)) }
    // Drop empty trailing pages left behind by an edit session.
    function tidy() { commit(L.normalize(JSON.parse(JSON.stringify(layout)))) }

    property Connections _apps: Connections {
        target: AppModel
        function onCountChanged() { root.reconcile() }
        function onModelReset() { root.reconcile() }
    }
    Component.onCompleted: { load(); _ready = true }
    Component.onDestruction: flush()
}
