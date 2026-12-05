// HomeLayout.js - pure layout logic of the home screen (no QML types, no state).
//
// A layout is plain JSON (this is also the on-disk format):
//   { version: 1, nextId: 1,
//     pages:  [ [item, ...], ... ],     // top-level items per page, in flow order
//     dock:   [ appItem, ... ],         // at most DOCK_MAX apps
//     hidden: [ appId, ... ] }          // installed apps the user removed from the home screen
// items:
//   { id: "app:<appId>",  type: "app",    appId }
//   { id: "folder:<n>",   type: "folder", name, apps: [appId, ...] }          // up to FOLDER_MAX (9 per folder page)
//   { id: "widget:<n>",   type: "widget", widget: "clock", size: "small"|"medium"|"large" }
// Items flow first-fit into the 4 x ROWS (6 by default, fewer on short screens) grid of their page (widgets span 2x2, 4x2, 4x4);
// what does not fit spills to the next page. Every mutator returns a NEW layout.
.pragma library

var COLS = 4
var ROWS = 6                   // rows per page: the screen decides (setRows), 6 on the reference

// Rows of the page grid (4..6): Theme.grid.rows, set by HomeLayoutModel before a layout is packed.
// Never below 4, the height of a large widget, or it could not be placed on any page.
function setRows(n) { ROWS = Math.max(4, Math.min(6, Math.floor(n) || 6)) }
var DOCK_MAX = 4
var FOLDER_PAGE = 9            // apps per folder page (3 x 3)
var FOLDER_PAGES = 15
var FOLDER_MAX = FOLDER_PAGE * FOLDER_PAGES
var MAX_PAGES = 15

function clone(o) { return JSON.parse(JSON.stringify(o)) }
function appItem(appId) { return { id: "app:" + appId, type: "app", appId: appId } }

function spanOf(item) {
    if (item.type === "widget") {
        if (item.size === "large") return { w: 4, h: 4 }
        if (item.size === "medium") return { w: 4, h: 2 }
        return { w: 2, h: 2 }
    }
    return { w: 1, h: 1 }
}

// First-fit packing. Returns { slots: [{item, col, row, w, h}], overflow: [item] }.
// rows: grid height in cells (default ROWS; the Today page packs without a limit).
function pack(items, rows) {
    var nRows = rows === undefined ? ROWS : rows
    var used = []
    for (var r = 0; r < nRows; ++r) used.push([false, false, false, false])
    var slots = [], overflow = []
    for (var i = 0; i < items.length; ++i) {
        var sp = spanOf(items[i]), placed = false
        for (var row = 0; row + sp.h <= nRows && !placed; ++row) {
            for (var col = 0; col + sp.w <= COLS && !placed; ++col) {
                var ok = true
                for (var dy = 0; dy < sp.h && ok; ++dy)
                    for (var dx = 0; dx < sp.w; ++dx)
                        if (used[row + dy][col + dx]) { ok = false; break }
                if (!ok) continue
                for (dy = 0; dy < sp.h; ++dy)
                    for (dx = 0; dx < sp.w; ++dx)
                        used[row + dy][col + dx] = true
                slots.push({ item: items[i], col: col, row: row, w: sp.w, h: sp.h })
                placed = true
            }
        }
        if (!placed) overflow.push(items[i])
    }
    return { slots: slots, overflow: overflow }
}

// Spill overflow to following pages, drop empty pages (keepEmpty: page index to keep), >= 1 page.
function normalize(l, keepEmpty) {
    var pages = l.pages
    for (var p = 0; p < pages.length; ++p) {
        var res = pack(pages[p])
        if (res.overflow.length === 0) continue
        var kept = []
        for (var s = 0; s < res.slots.length; ++s) kept.push(res.slots[s].item)
        // keep order: items that fit stay, the rest go to the front of the next page
        pages[p] = kept
        if (p + 1 >= pages.length) pages.push([])
        pages[p + 1] = res.overflow.concat(pages[p + 1])
    }
    var out = []
    for (p = 0; p < pages.length; ++p)
        if (pages[p].length > 0 || p === keepEmpty) out.push(pages[p])
    if (out.length === 0) out.push([])
    l.pages = out
    return l
}

function empty() { return { version: 1, nextId: 1, pages: [[]], dock: [], hidden: [], today: defaultToday() } }

// Widgets of the Today page (left of page 0), in flow order: Clock S, Batteries S, Weather M, Calendar M.
function defaultToday() {
    return [{ id: "today:1", type: "widget", widget: "clock", size: "small" },
            { id: "today:2", type: "widget", widget: "battery", size: "small" },
            { id: "today:3", type: "widget", widget: "weather", size: "medium" },
            { id: "today:4", type: "widget", widget: "calendar", size: "medium" }]
}
function addTodayWidget(layout, widget, size) {
    var l = clone(layout)
    if (!Array.isArray(l.today)) l.today = []
    l.today.unshift({ id: "today:w" + l.nextId++, type: "widget", widget: widget, size: size })
    return l
}
function removeToday(layout, id) {
    var l = clone(layout)
    l.today = (l.today || []).filter(function (it) { return it.id !== id })
    return l
}
function moveToday(layout, id, index) {
    var l = clone(layout)
    var t = l.today || []
    var from = -1
    for (var i = 0; i < t.length; ++i) if (t[i].id === id) from = i
    if (from < 0) return layout
    var it = t.splice(from, 1)[0]
    t.splice(Math.max(0, Math.min(index, t.length)), 0, it)
    l.today = t
    return l
}

function allAppIds(l) {
    var ids = []
    var p, i
    for (p = 0; p < l.pages.length; ++p)
        for (i = 0; i < l.pages[p].length; ++i) {
            var it = l.pages[p][i]
            if (it.type === "app") ids.push(it.appId)
            else if (it.type === "folder") ids = ids.concat(it.apps)
        }
    for (i = 0; i < l.dock.length; ++i) ids.push(l.dock[i].appId)
    return ids
}

// Preferred dock apps for a first run: phone, messages, browser, camera. Each slot is matched by
// desktop categories first, then by known postmarketOS app ids, then by words in the id, name,
// generic name and keywords. `not` lists categories that disqualify a category match.
var DOCK_SPECS = [
    { cats: ["Telephony"], not: ["InstantMessaging", "Chat"],
      ids: ["org.gnome.calls", "org.kde.plasma.dialer", "org.kde.phone.dialer", "sm.puri.calls"],
      words: ["phone", "dialer", "calls"] },
    { cats: ["InstantMessaging", "Chat"], not: [],
      ids: ["sm.puri.chatty", "org.kde.spacebar", "org.gnome.chatty", "im.dino.dino"],
      words: ["message", "sms", "chat"] },
    { cats: ["WebBrowser"], not: [],
      ids: ["org.mozilla.firefox", "firefox", "firefox-esr", "org.gnome.epiphany", "org.gnome.epiphany.webapp", "org.kde.angelfish"],
      words: ["browser", "firefox", "epiphany", "web"] },
    { cats: [], not: [],
      ids: ["org.postmarketos.megapixels", "org.gnome.snapshot", "org.gnome.cheese", "org.kde.kamoso"],
      words: ["camera"] }
]
function _has(list, wanted) {
    for (var i = 0; list && i < list.length; ++i)
        if (wanted.indexOf(list[i]) >= 0) return true
    return false
}
function _matchDock(spec, a) {
    var id = String(a.appId).toLowerCase()
    var cats = a.categories || []
    if (spec.cats.length && _has(cats, spec.cats) && !_has(cats, spec.not)) return 1
    for (var i = 0; i < spec.ids.length; ++i)
        if (id === spec.ids[i] || id === spec.ids[i] + ".desktop") return 2
    // The app's own id / name beat a mention in its generic name or keywords (a gallery lists
    // "camera" among its keywords; it must not take the camera slot from the camera app).
    var own = (id + " " + (a.name || "")).toLowerCase()
    var more = ((a.genericName || "") + " " + (a.keywords || []).join(" ")).toLowerCase()
    for (var w = 0; w < spec.words.length; ++w)
        if (own.indexOf(spec.words[w]) >= 0) return 3
    for (w = 0; w < spec.words.length; ++w)
        if (more.indexOf(spec.words[w]) >= 0) return 4
    return 0
}
function defaultLayout(apps) {   // apps: [{appId, name, genericName?, categories?, keywords?}]
    var l = empty(), used = {}
    for (var d = 0; d < DOCK_SPECS.length; ++d) {
        var best = -1, bestRank = 99
        for (var a = 0; a < apps.length; ++a) {
            if (used[apps[a].appId]) continue
            var rank = _matchDock(DOCK_SPECS[d], apps[a])
            if (rank > 0 && rank < bestRank) { best = a; bestRank = rank }
        }
        if (best >= 0) { l.dock.push(appItem(apps[best].appId)); used[apps[best].appId] = true }
    }
    for (a = 0; a < apps.length; ++a)
        if (!used[apps[a].appId]) l.pages[0].push(appItem(apps[a].appId))
    return normalize(l)
}

// Put an app back on the home screen: it leaves `hidden` and is appended to `page` (default: the
// last page). Does nothing if the app is not installed (installedIds given) or already placed.
function unhide(layout, appId, page, installedIds) {
    var l = clone(layout)
    if (installedIds && installedIds.indexOf(appId) < 0) return layout
    if (find(l, "app:" + appId)) return layout
    l.hidden = (l.hidden || []).filter(function (id) { return id !== appId })
    var p = page === undefined ? l.pages.length - 1 : Math.max(0, Math.min(page, l.pages.length - 1))
    l.pages[p].push(appItem(appId))
    return normalize(l)
}

// Bring a stored layout in line with the installed apps: unknown apps are dropped,
// new apps are appended, empty folders vanish. installedIds: [appId].
// newToHome=false (Settings > Home Screen > New Apps: App Library Only): apps that appeared since the layout
// was saved are hidden from the pages instead of appended to the last one.
function reconcile(stored, installedIds, newToHome) {
    var l = clone(stored), have = {}, i, p
    for (i = 0; i < installedIds.length; ++i) have[installedIds[i]] = true
    var seen = {}
    function keep(id) { if (!have[id] || seen[id]) return false; seen[id] = true; return true }
    for (p = 0; p < l.pages.length; ++p) {
        var out = []
        for (i = 0; i < l.pages[p].length; ++i) {
            var it = l.pages[p][i]
            if (it.type === "app") { if (keep(it.appId)) out.push(it) }
            else if (it.type === "folder") {
                it.apps = it.apps.filter(keep)
                if (it.apps.length === 1) out.push(appItem(it.apps[0]))
                else if (it.apps.length > 0) out.push(it)
            } else out.push(it)
        }
        l.pages[p] = out
    }
    l.dock = l.dock.filter(function (it) { return keep(it.appId) }).slice(0, DOCK_MAX)
    l.hidden = (l.hidden || []).filter(function (id) { return have[id] })
    var hidden = {}
    for (i = 0; i < l.hidden.length; ++i) hidden[l.hidden[i]] = true
    var last = l.pages.length - 1
    for (i = 0; i < installedIds.length; ++i)
        if (!seen[installedIds[i]] && !hidden[installedIds[i]]) {
            if (newToHome === false) l.hidden.push(installedIds[i])
            else l.pages[last].push(appItem(installedIds[i]))
        }
    return normalize(l)
}

// Where an item (by id) lives: {where:"page", page, index} | {where:"dock", index}
// | {where:"folder", page, index (folder), sub} (apps inside folders) | null
function find(l, id) {
    var p, i
    for (p = 0; p < l.pages.length; ++p)
        for (i = 0; i < l.pages[p].length; ++i) if (l.pages[p][i].id === id) return { where: "page", page: p, index: i }
    for (i = 0; i < l.dock.length; ++i) if (l.dock[i].id === id) return { where: "dock", index: i }
    if (id.indexOf("app:") === 0) {
        var appId = id.substring(4)
        for (p = 0; p < l.pages.length; ++p)
            for (i = 0; i < l.pages[p].length; ++i) {
                var it = l.pages[p][i]
                if (it.type === "folder") {
                    var s = it.apps.indexOf(appId)
                    if (s >= 0) return { where: "folder", page: p, index: i, sub: s }
                }
            }
    }
    return null
}

function itemById(l, id) {
    var f = find(l, id)
    if (!f) return null
    if (f.where === "page") return l.pages[f.page][f.index]
    if (f.where === "dock") return l.dock[f.index]
    return appItem(id.substring(4))
}

// Take an item out of wherever it is (mutates l); returns the item or null.
function _take(l, id) {
    var f = find(l, id)
    if (!f) return null
    if (f.where === "page") return l.pages[f.page].splice(f.index, 1)[0]
    if (f.where === "dock") return l.dock.splice(f.index, 1)[0]
    var folder = l.pages[f.page][f.index]
    folder.apps.splice(f.sub, 1)
    if (folder.apps.length === 0) l.pages[f.page].splice(f.index, 1)
    else if (folder.apps.length === 1) l.pages[f.page][f.index] = appItem(folder.apps[0])  // a folder of one dissolves
    return appItem(id.substring(4))
}

// Move an item to (page, index). page === pages.length appends a new page.
// Used both for the committed layout and for the live drag preview.
function move(layout, id, page, index, keepEmpty) {
    var l = clone(layout)
    var item = _take(l, id)
    if (!item) return l
    while (page >= l.pages.length) l.pages.push([])
    var arr = l.pages[page]
    arr.splice(Math.max(0, Math.min(index, arr.length)), 0, item)
    return normalize(l, keepEmpty === undefined ? -1 : keepEmpty)
}

function moveToDock(layout, id, index) {
    var l = clone(layout)
    var item = _take(l, id)
    if (!item) return l
    if (item.type !== "app" || l.dock.length >= DOCK_MAX) {
        l.pages[l.pages.length - 1].push(item)
        return normalize(l)
    }
    l.dock.splice(Math.max(0, Math.min(index, l.dock.length)), 0, item)
    return normalize(l)
}

// Drop `draggedId` onto app `targetId`: both become a folder at the target's place.
function createFolder(layout, targetId, draggedId, name) {
    var l = clone(layout)
    if (targetId === draggedId) return l
    var t = find(l, targetId)
    if (!t || t.where !== "page" || l.pages[t.page][t.index].type !== "app") return l
    var dragged = _take(l, draggedId)
    if (!dragged || dragged.type !== "app") return layout
    t = find(l, targetId)
    var target = l.pages[t.page][t.index]
    var folder = { id: "folder:" + l.nextId++, type: "folder", name: name || "Folder", apps: [target.appId, dragged.appId] }
    l.pages[t.page][t.index] = folder
    return normalize(l)
}

function addToFolder(layout, folderId, draggedId) {
    var l = clone(layout)
    var t = find(l, folderId)
    if (!t || t.where !== "page") return l
    var folder = l.pages[t.page][t.index]
    if (folder.type !== "folder" || folder.apps.length >= FOLDER_MAX) return layout
    var f = find(l, draggedId)
    if (f && f.where === "folder" && l.pages[f.page][f.index] === folder) return layout
    var dragged = _take(l, draggedId)
    if (!dragged || dragged.type !== "app") return layout
    t = find(l, folderId)
    l.pages[t.page][t.index].apps.push(dragged.appId)
    return normalize(l)
}

function reorderInFolder(layout, folderId, appId, index) {
    var l = clone(layout)
    var t = find(l, folderId)
    if (!t) return l
    var apps = l.pages[t.page][t.index].apps
    var from = apps.indexOf(appId)
    if (from < 0) return l
    apps.splice(from, 1)
    apps.splice(Math.max(0, Math.min(index, apps.length)), 0, appId)
    return l
}

function renameFolder(layout, folderId, name) {
    var l = clone(layout)
    var t = find(l, folderId)
    if (t && t.where === "page") l.pages[t.page][t.index].name = name
    return l
}

// Remove an item from the home screen. Apps are remembered in `hidden` (still installed,
// reachable from the App Library); removing a folder hides all of its apps the same way.
function remove(layout, id) {
    var l = clone(layout)
    var f = find(l, id)
    if (!f) return l
    if (f.where === "page" && l.pages[f.page][f.index].type === "folder") {
        var folder = l.pages[f.page].splice(f.index, 1)[0]
        for (var i = 0; i < folder.apps.length; ++i)
            if (l.hidden.indexOf(folder.apps[i]) < 0) l.hidden.push(folder.apps[i])
        return normalize(l)
    }
    var item = _take(l, id)
    if (item && item.type === "app" && l.hidden.indexOf(item.appId) < 0) l.hidden.push(item.appId)
    return normalize(l)
}

function addWidget(layout, widget, size, page) {
    var l = clone(layout)
    var p = page === undefined ? l.pages.length - 1 : Math.max(0, Math.min(page, l.pages.length - 1))
    // top of the page: widgets read best first
    l.pages[p].unshift({ id: "widget:" + l.nextId++, type: "widget", widget: widget, size: size })
    return normalize(l)
}

// Change the size of a placed widget (long-press menu size row); the page re-packs.
function resizeWidget(layout, id, size) {
    var l = clone(layout)
    var f = find(l, id)
    if (!f || f.where !== "page") return layout
    var it = l.pages[f.page][f.index]
    if (it.type !== "widget" || it.size === size) return layout
    it.size = size
    return normalize(l)
}

// Flat description used by the view: [{key, item, page, col, row, w, h, dock, index}]
function slots(l) {
    var out = [], p, s
    for (p = 0; p < l.pages.length; ++p) {
        var res = pack(l.pages[p])
        for (s = 0; s < res.slots.length; ++s) {
            var sl = res.slots[s]
            out.push({ key: sl.item.id, item: sl.item, page: p, col: sl.col, row: sl.row, w: sl.w, h: sl.h, dock: false, index: s })
        }
    }
    for (s = 0; s < l.dock.length; ++s)
        out.push({ key: l.dock[s].id, item: l.dock[s], page: 0, col: s, row: 0, w: 1, h: 1, dock: true, index: s, dockCount: l.dock.length })
    return out
}
