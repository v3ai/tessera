.pragma library
// Pure helpers for the App Library: category mapping, cards, alphabetical index.

const OTHER = "other"
// Display order of the automatic category cards after Suggestions / Recently Added.
const CATEGORIES = [
    { id: "social", title: "Social" },
    { id: "productivity", title: "Productivity" },
    { id: "utilities", title: "Utilities" },
    { id: "entertainment", title: "Entertainment" },
    { id: "creativity", title: "Creativity" },
    { id: "information", title: "Information & Reading" },
    { id: OTHER, title: "Other" }
]

function _table(bucket, names) {
    const t = {}
    names.split(" ").forEach(n => { t[n] = bucket })
    return t
}
// Specific freedesktop categories win over the generic main categories.
const SPECIFIC = Object.assign({},
    _table("social", "Chat InstantMessaging IRCClient VideoConference Telephony TelephonyTools Email ContactManagement Feed P2P"),
    _table("productivity", "Office Calendar ProjectManagement Spreadsheet WordProcessor Presentation TextEditor Finance Database Dictionary"),
    _table("utilities", "Utility System Settings DesktopSettings HardwareSettings Calculator FileManager TerminalEmulator Monitor Accessibility Security PackageManager Archiving Clock FileTools"),
    _table("entertainment", "Audio Video Player Music Game Amusement ArcadeGame BoardGame CardGame Sports Midi Mixer Tuner TV Radio"),
    _table("creativity", "Graphics Photography RasterGraphics VectorGraphics 2DGraphics 3DGraphics Scanning Publishing AudioVideoEditing Recorder Viewer"),
    _table("information", "WebBrowser News Education Science Maps Geography Documentation Literature Languages Reader Weather Astronomy"))
const GENERIC = Object.assign({},
    _table("information", "Network"),
    _table("entertainment", "AudioVideo Game"),
    _table("productivity", "Development"),
    _table("utilities", "Settings System Utility"))

function categoryOf(categories) {
    const list = (categories || []).filter(c => c.length > 0)
    for (const c of list)
        if (SPECIFIC[c])
            return SPECIFIC[c]
    for (const c of list)
        if (GENERIC[c])
            return GENERIC[c]
    return OTHER
}

// Display title of a category id ("" if unknown).
function categoryTitle(id) {
    for (const c of CATEGORIES)
        if (c.id === id)
            return c.title
    return ""
}
function otherCategory() { return OTHER }

function letterOf(name) {
    const c = (name || "").trim().charAt(0).toUpperCase()
    return (c >= "A" && c <= "Z") ? c : "#"
}

function sortedByName(apps) {
    return apps.slice().sort((a, b) => {
        const la = letterOf(a.name), lb = letterOf(b.name)
        if (la !== lb)
            return la === "#" ? 1 : lb === "#" ? -1 : (la < lb ? -1 : 1)
        const ka = (a.name || "").toLowerCase(), kb = (b.name || "").toLowerCase()
        return ka < kb ? -1 : ka > kb ? 1 : 0
    })
}

function alphabet() {
    const l = []
    for (let i = 0; i < 26; ++i)
        l.push(String.fromCharCode(65 + i))
    l.push("#")
    return l
}

// First row of every letter in `rows` (sorted by sortedByName): { "A": 0, "C": 3 ... }
function letterIndex(rows) {
    const idx = {}
    rows.forEach((r, i) => {
        const l = letterOf(r.name)
        if (idx[l] === undefined)
            idx[l] = i
    })
    return idx
}

// Row for a scrubber letter: the letter itself or the next available one
// (the last row when past the end). -1 for an empty list.
function rowForLetter(rows, letter) {
    if (rows.length === 0)
        return -1
    const idx = letterIndex(rows)
    const abc = alphabet()
    for (let i = abc.indexOf(letter); i >= 0 && i < abc.length; ++i)
        if (idx[abc[i]] !== undefined)
            return idx[abc[i]]
    return rows.length - 1
}

// Build the card list. apps: AppModel maps in model order; recents: app ids,
// most recently launched first.
//   card = { id, title, apps: [...], launchOnly: bool }
// Suggestions/Recently Added hold up to 7 apps and launch directly; the others
// hold every app of the category (sorted by name).
// ---- usage (spec 10.2): launches in the last 14 days, kept by the library as
// {appId: [ms timestamps]} (persisted through SettingsStore).
const DAY_MS = 86400000
const WINDOW_MS = 14 * DAY_MS
const TIME_OF_DAY_MS = 2 * 3600000     // a launch within +-2 h of the current time of day counts double
const MAX_PER_APP = 200

function _inWindow(t, now) { return t <= now && now - t <= WINDOW_MS }

// Launches of an app in the window.
function launchesOf(history, appId, now) {
    const list = (history || {})[appId] || []
    let n = 0
    for (const t of list) if (_inWindow(t, now)) ++n
    return n
}

// Suggestion score: launches in the window, the ones near the current time of day count double.
function suggestionScore(history, appId, now) {
    const list = (history || {})[appId] || []
    let score = 0
    for (const t of list) {
        if (!_inWindow(t, now)) continue
        const d = ((now - t) % DAY_MS + DAY_MS) % DAY_MS
        score += Math.min(d, DAY_MS - d) <= TIME_OF_DAY_MS ? 2 : 1
    }
    return score
}

// A new history with `appId` launched at `now`; entries outside the window are dropped.
function recordLaunch(history, appId, now) {
    const out = {}
    const src = history || {}
    for (const id in src) {
        const kept = (src[id] || []).filter(t => _inWindow(t, now))
        if (kept.length > 0) out[id] = kept
    }
    out[appId] = (out[appId] || []).concat([now]).slice(-MAX_PER_APP)
    return out
}

function _byName(a, b) {
    const x = (a.name || "").toLocaleLowerCase(), y = (b.name || "").toLocaleLowerCase()
    return x < y ? -1 : x > y ? 1 : 0
}

// Cards in display order. `recents`: app ids launched from the library this session (newest
// first), `history`/`now`: usage (see above). Card rules:
//  - Suggestions: 4 apps by suggestion score, padded with recents and then model order.
//  - Recently Added: newest installs first (addedAt, else reverse model order), up to 7.
//  - Categories: ordered by launches in the window (ties by title, "Other" last); apps inside
//    by launches (ties by name). Each app is in exactly one category card.
function buildCards(apps, recents, history, now) {
    const cards = []
    const byId = {}
    apps.forEach(a => { byId[a.appId] = a })
    now = now || 0

    const scored = apps.map(a => ({ a: a, s: suggestionScore(history, a.appId, now) }))
                       .filter(x => x.s > 0)
    scored.sort((x, y) => y.s - x.s || _byName(x.a, y.a))
    const suggested = scored.map(x => x.a).slice(0, 4)
    ;(recents || []).forEach(id => { if (byId[id] && suggested.length < 4 && suggested.indexOf(byId[id]) < 0) suggested.push(byId[id]) })
    for (const a of apps) {
        if (suggested.length >= 4)
            break
        if (suggested.indexOf(a) < 0)
            suggested.push(a)
    }
    if (suggested.length > 0)
        cards.push({ id: "suggestions", title: "Suggestions", apps: suggested, launchOnly: true })

    // Newest first: by addedAt when the model provides it, else reverse model order.
    const withIdx = apps.map((a, i) => ({ a: a, i: i }))
    withIdx.sort((x, y) => {
        const dx = Number(x.a.addedAt || 0), dy = Number(y.a.addedAt || 0)
        return dx !== dy ? dy - dx : y.i - x.i
    })
    const recent = withIdx.slice(0, 7).map(x => x.a)
    if (recent.length > 0)
        cards.push({ id: "recent", title: "Recently Added", apps: recent, launchOnly: true })

    const buckets = {}
    apps.forEach(a => {
        const c = categoryOf(a.categories)
        ;(buckets[c] = buckets[c] || []).push(a)
    })
    const cats = []
    CATEGORIES.forEach(c => {
        const list = buckets[c.id]
        if (!list || list.length === 0)
            return
        const uses = {}
        let total = 0
        list.forEach(a => { uses[a.appId] = launchesOf(history, a.appId, now); total += uses[a.appId] })
        const ordered = list.slice().sort((x, y) => uses[y.appId] - uses[x.appId] || _byName(x, y))
        cats.push({ card: { id: c.id, title: c.title, apps: ordered, launchOnly: false }, total: total })
    })
    cats.sort((x, y) => {
        if ((x.card.id === OTHER) !== (y.card.id === OTHER)) return x.card.id === OTHER ? 1 : -1
        if (y.total !== x.total) return y.total - x.total
        return x.card.title < y.card.title ? -1 : x.card.title > y.card.title ? 1 : 0
    })
    cats.forEach(x => cards.push(x.card))
    return cards
}
