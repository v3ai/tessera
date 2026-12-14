.pragma library
// The map of Settings: every panel with its page, glyph and tint, plus finer-grained search targets
// ("Brightness" lives on the Display page). Panel ids are the tessera-settings:// names.
// `row` is the objectName of the row a search result points at: the page scrolls to it and pulses it.

var panels = [
    { id: "wifi",          title: "Wi-Fi",                page: "WifiPage.qml",          glyph: "wifi",          tint: "blue",   keywords: "wifi wi fi wlan hotspot wireless network internet join password known networks forget" },
    { id: "bluetooth",     title: "Bluetooth",            page: "BluetoothPage.qml",     glyph: "bluetooth",     tint: "blue",   keywords: "bt wireless headphones pair devices speaker discoverable" },
    { id: "mobile",        title: "Mobile Data",          page: "MobilePage.qml",        glyph: "mobile",        tint: "green",  keywords: "cellular sim esim pin carrier data roaming signal" },
    { id: "battery",       title: "Battery",              page: "BatteryPage.qml",       glyph: "battery",       tint: "green",  keywords: "power low power mode charge level usage" },
    { id: "general",       title: "General",              page: "GeneralPage.qml",       glyph: "general",       tint: "gray",   keywords: "about software update date time language region storage keyboard reset shut down" },
    { id: "accessibility", title: "Accessibility",        page: "AccessibilityPage.qml", glyph: "accessibility", tint: "blue",   keywords: "reduce motion larger text bold contrast transparency vision" },
    { id: "display",       title: "Display & Brightness", page: "DisplayPage.qml",       glyph: "display",       tint: "blue",   keywords: "dark light appearance automatic brightness text size auto-lock screen timeout" },
    { id: "home",          title: "Home Screen & App Library", page: "HomeScreenPage.qml", glyph: "home",        tint: "indigo", keywords: "icons labels badges app library dock" },
    { id: "wallpaper",     title: "Wallpaper",            page: "WallpaperPage.qml",     glyph: "wallpaper",     tint: "teal",   keywords: "background lock screen home screen picture" },
    { id: "notifications", title: "Notifications",        page: "NotificationsPage.qml", glyph: "bell",          tint: "red",    keywords: "alerts banners sounds allow apps previews" },
    { id: "sound",         title: "Sounds & Haptics",     page: "SoundPage.qml",         glyph: "sound",         tint: "pink",   keywords: "volume ringtone ringer keyboard clicks vibration haptics" },
    { id: "focus",         title: "Focus",                page: "FocusPage.qml",         glyph: "moon",          tint: "indigo", keywords: "dnd do not disturb quiet silence schedule calls" },
    { id: "vera",          title: "Vera",                 page: "VeraPage.qml",          glyph: "vera",          tint: "indigo", keywords: "voice assistant hey vera speak talk microphone listen wake word say ask power button hold" },
    { id: "passcode",      title: "Passcode",             page: "PasscodePage.qml",      glyph: "lock",          tint: "green",  keywords: "security pin code lock privacy unlock face" },
    { id: "appimages",     title: "Downloaded Apps",      page: "AppImagesPage.qml",     glyph: "package",       tint: "green",  keywords: "appimage install delete uninstall apps programs" },
    { id: "developer",     title: "Developer",            page: "DeveloperPage.qml",     glyph: "developer",     tint: "gray",   keywords: "debug performance overlay fps frame time gpu load clock dropped frames profiling" }
]

// Pages that live below General (reached by their own deep link as well).
var general = [
    { id: "about",    title: "About",             page: "AboutPage.qml",    glyph: "info",     tint: "gray",   keywords: "device name model version imei serial" },
    { id: "update",   title: "Software Update",   page: "UpdatePage.qml",   glyph: "update",   tint: "gray",   keywords: "upgrade version check" },
    { id: "storage",  title: "Storage",           page: "StoragePage.qml",  glyph: "storage",  tint: "gray",   keywords: "space disk free full apps photos" },
    { id: "datetime", title: "Date & Time",       page: "DateTimePage.qml", glyph: "clock",    tint: "blue",   keywords: "clock 24-hour time zone set" },
    { id: "keyboard", title: "Keyboard",          page: "KeyboardPage.qml", glyph: "keyboard", tint: "gray",   keywords: "typing auto-correction capitalisation spelling predictive shortcut" },
    { id: "language", title: "Language & Region", page: "LanguagePage.qml", glyph: "globe",    tint: "indigo", keywords: "locale english format" },
    { id: "reset",    title: "Transfer or Reset", page: "ResetPage.qml",    glyph: "reset",    tint: "gray",   keywords: "reset all settings defaults erase" }
]

// Pages below another panel: `under` is pushed first (a list: each in turn).
var nested = [
    { id: "esim", title: "eSIM", page: "EsimPage.qml", under: "mobile", glyph: "mobile", tint: "green", keywords: "e-sim embedded sim carrier plan line switch profile eid" },
    { id: "addesim", title: "Add eSIM", page: "AddEsimPage.qml", under: ["mobile", "esim"], glyph: "mobile", tint: "green", keywords: "qr code scan activation code carrier transfer number lpa sm-dp" },
    { id: "voicereplies", title: "Voice Replies", page: "VoiceRepliesPage.qml", under: "vera", glyph: "vera", tint: "indigo", keywords: "vera speak spoken reply answers silent always never aloud" },
    { id: "iconpacks", title: "Icon Pack", page: "IconPacksPage.qml", under: "home", glyph: "home", tint: "indigo", keywords: "icons theme packs launcher download look style" },
    { id: "displaytext", title: "Display & Text Size", page: "DisplayTextPage.qml", under: "accessibility", glyph: "textsize", tint: "blue", keywords: "bold larger text button shapes on off labels contrast transparency colour" }
]

// Deep-link aliases: tessera-settings:privacy, ...
var aliases = { voice: "vera", assistant: "vera", "hey-vera": "vera", privacy: "passcode", faceunlock: "passcode", face: "passcode", sounds: "sound", dnd: "focus", "do-not-disturb": "focus", cellular: "mobile",
                "add-esim": "addesim", brightness: "display", appearance: "display", "software-update": "update", language: "language" }

var searchOnly = [
    { title: "Airplane Mode",     parent: "Settings",             panel: "root",          row: "row-airplane",      glyph: "airplane",      tint: "orange", keywords: "flight offline radios" },
    { title: "Brightness",        parent: "Display & Brightness", panel: "display",       row: "row-brightness",    glyph: "display",       tint: "blue",   keywords: "dim screen light" },
    { title: "Text Size",         parent: "Display & Brightness", panel: "display",       row: "textSizeNav",       glyph: "display",       tint: "blue",   keywords: "font larger smaller" },
    { title: "Blur Quality",      parent: "Display & Brightness", panel: "display",       row: "blurQualityRow",    glyph: "display",       tint: "blue",   keywords: "blur efficient full smooth performance glass material" },
    { title: "Show Touches",         parent: "Developer",         panel: "developer",     row: "showTouchesRow",    glyph: "developer",     tint: "gray",   keywords: "touch points finger ring pointer debug display taps gesture bezel" },
    { title: "Performance Overlay", parent: "Developer",         panel: "developer",     row: "perfOverlayRow",    glyph: "developer",     tint: "gray",   keywords: "fps frame time gpu load jank stutter dropped frames debug" },
    { title: "Voice Assistant",   parent: "Vera",             panel: "vera",          row: "assistantRow",      glyph: "vera",          tint: "indigo", keywords: "vera hey turn on off enable disable speech microphone listen" },
    { title: "Listen for \u201cHey Vera\u201d", parent: "Vera",     panel: "vera",          row: "wakeWordRow",       glyph: "vera",          tint: "indigo", keywords: "wake word phrase voice assistant microphone" },
    { title: "Press and Hold Power for Vera", parent: "Vera",    panel: "vera",          row: "pressPowerRow",     glyph: "vera",          tint: "indigo", keywords: "side button power key voice assistant power menu" },
    { title: "Allow Vera When Locked", parent: "Vera",           panel: "vera",          row: "whenLockedRow",     glyph: "vera",          tint: "indigo", keywords: "lock screen voice assistant" },
    { title: "Icon Style",        parent: "Home Screen & App Library", panel: "home",    row: "iconStyleRow",      glyph: "home",          tint: "indigo", keywords: "dark tinted color colour icons appearance automatic" },
    { title: "Wallpaper Parallax", parent: "Display & Brightness", panel: "display",     row: "parallaxRow",       glyph: "display",       tint: "blue",   keywords: "tilt motion wallpaper sensor depth" },
    { title: "Keep Apps Ready",   parent: "Battery",              panel: "battery",       row: "appsPrewarm",       glyph: "battery",       tint: "green",  keywords: "prewarm preload launch speed memory ram background apps open faster" },
    { title: "Keep Face Unlock Ready", parent: "Passcode",        panel: "passcode",      row: "facePrewarm",       glyph: "lock",          tint: "green",  keywords: "face prewarm camera faster scan battery memory" },
    { title: "Device Report",     parent: "About",                panel: "about",         row: "deviceRow",         glyph: "info",          tint: "gray",   keywords: "bug report tester profile tier gpu ram cores sensors capabilities copy feedback" },
    { title: "Auto-Lock",         parent: "Display & Brightness", panel: "display",       row: "autoLockRow",       glyph: "display",       tint: "blue",   keywords: "screen timeout sleep" },
    { title: "Dark Mode",         parent: "Display & Brightness", panel: "display",       row: "darkCard",          glyph: "display",       tint: "blue",   keywords: "appearance night theme" },
    { title: "Bold Text",         parent: "Display & Text Size",  panel: "displaytext",   row: "boldText",          glyph: "textsize",      tint: "blue",   keywords: "font weight heavier" },
    { title: "Larger Text",       parent: "Display & Text Size",  panel: "displaytext",   row: "largerTextRow",     glyph: "textsize",      tint: "blue",   keywords: "accessibility sizes font" },
    { title: "Increase Contrast", parent: "Display & Text Size",  panel: "displaytext",   row: "increaseContrast",  glyph: "textsize",      tint: "blue",   keywords: "colours darker outlines" },
    { title: "Reduce Transparency", parent: "Display & Text Size", panel: "displaytext",  row: "reduceTransparency", glyph: "textsize",     tint: "blue",   keywords: "blur solid material" },
    { title: "Reduce Motion",     parent: "Accessibility",        panel: "accessibility", row: "reduceMotion",      glyph: "accessibility", tint: "blue",   keywords: "animations springs" },
    { title: "Low Power Mode",    parent: "Battery",              panel: "battery",       row: "lowPowerToggle",    glyph: "battery",       tint: "green",  keywords: "save power" },
    { title: "Do Not Disturb",    parent: "Focus",                panel: "focus",         row: "",                  glyph: "moon",          tint: "indigo", keywords: "silence quiet" },
    { title: "Show Previews",     parent: "Notifications",        panel: "notifications", row: "previewsRow",       glyph: "bell",          tint: "red",    keywords: "lock screen content hide" },
    { title: "Ringtone",          parent: "Sounds & Haptics",     panel: "sound",         row: "",                  glyph: "sound",         tint: "pink",   keywords: "tone call" },
    { title: "Keyboard Clicks",   parent: "Sounds & Haptics",     panel: "sound",         row: "keyboardClicks",    glyph: "sound",         tint: "pink",   keywords: "typing sound" },
    { title: "Keyboard Haptics",  parent: "Sounds & Haptics",     panel: "sound",         row: "keyboardHaptics",   glyph: "sound",         tint: "pink",   keywords: "typing vibration" },
    { title: "SIM PIN",           parent: "Mobile Data",          panel: "mobile",        row: "",                  glyph: "mobile",        tint: "green",  keywords: "card lock" },
    { title: "Known Networks",    parent: "Wi-Fi",                panel: "wifi",          row: "",                  glyph: "wifi",          tint: "blue",   keywords: "saved forget" },
    { title: "Change Passcode",   parent: "Passcode",             panel: "passcode",      row: "change",            glyph: "lock",          tint: "green",  keywords: "pin code 4-digit 4 digit four digit 6-digit 6 digit six numeric custom options format password login sudo ssh" },
    { title: "Require Passcode",  parent: "Passcode",             panel: "passcode",      row: "requireAfterRow",   glyph: "lock",          tint: "green",  keywords: "lock delay grace after minutes" },
    { title: "Face Unlock",       parent: "Passcode",             panel: "passcode",      row: "faceToggle",        glyph: "face",          tint: "green",  keywords: "face camera biometric unlock enrol" },
    { title: "Time Zone",         parent: "Date & Time",          panel: "datetime",      row: "zoneRow",           glyph: "clock",         tint: "blue",   keywords: "city region" },
    { title: "IMEI",              parent: "About",                panel: "about",         row: "imeiRow",           glyph: "info",          tint: "gray",   keywords: "modem serial" },
    { title: "EID",               parent: "About",                panel: "about",         row: "eidRow",            glyph: "info",          tint: "gray",   keywords: "esim chip number carrier" },
    { title: "Device Name",       parent: "About",                panel: "about",         row: "nameRow",           glyph: "info",          tint: "gray",   keywords: "rename hostname phone name" }
]

// Shown under "Suggestions" while the search field is focused and empty.
var suggestions = ["wifi", "display", "wallpaper", "battery"]

function find(id) {
    id = aliases[id] || id
    for (var i = 0; i < panels.length; ++i)
        if (panels[i].id === id) return panels[i]
    for (var j = 0; j < general.length; ++j)
        if (general[j].id === id) return general[j]
    for (var k = 0; k < nested.length; ++k)
        if (nested[k].id === id) return nested[k]
    return null
}

function isPanel(id) { return find(id) !== null }
function isGeneral(id) {
    for (var j = 0; j < general.length; ++j)
        if (general[j].id === id) return true
    return false
}

// A result entry for a panel (used by suggestions).
function entryFor(id) {
    var e = find(id)
    if (!e) return null
    return { kind: "panel", title: e.title, parent: isGeneral(e.id) ? "General" : "", panel: e.id, row: "", glyph: e.glyph, tint: e.tint }
}

// Results for the search field, best first: panels (and pages below General) whose title matches,
// then settings inside panels whose title matches, then titles with the text inside a word
// ("sim" in "eSIM"), then keyword matches. Within each: prefix first, then the order of the lists above.
function search(text) {
    var tokens = text.trim().toLowerCase().split(/\s+/).filter(function (t) { return t !== "" })
    if (tokens.length === 0) return []
    var out = []
    // Punctuation and spaces are ignored on both sides: "wifi" finds "Wi-Fi", "autolock" "Auto-Lock".
    function norm(t) { return t.toLowerCase().replace(/[^a-z0-9]/g, "") }
    function rankToken(tok, titleN, titleWords, kwRaw, kwWords) {
        var q = norm(tok)
        if (q === "") return 0
        var at = titleN.indexOf(q)
        if (at === 0) return 0
        if (at > 0) return titleWords.some(w => w.indexOf(q) === 0) ? 1 : 12
        if (kwRaw.indexOf(tok) >= 0) return 20
        for (var w = 0; w < kwWords.length; ++w)
            if (kwWords[w].indexOf(q) >= 0) return 20
        return -1
    }
    function consider(e, kind, panelId, parentTitle, row) {
        var titleN = norm(e.title)
        var titleWords = e.title.toLowerCase().split(/[^a-z0-9]+/)
        var kwRaw = (e.keywords || "").toLowerCase()
        var kwWords = kwRaw.split(/\s+/).map(norm)
        // Every word must match; the entry ranks by its weakest word. Title matches: panels before
        // the settings inside them; keyword-only matches come last.
        var rank = 0
        for (var t = 0; t < tokens.length && rank >= 0; ++t) {
            var r = rankToken(tokens[t], titleN, titleWords, kwRaw, kwWords)
            rank = r < 0 ? -1 : Math.max(rank, r)
        }
        if (rank >= 0)
            out.push({ kind: kind, order: out.length, rank: rank + (kind === "panel" ? 0 : 10), title: e.title, parent: parentTitle || "",
                       panel: panelId, row: row || "", glyph: e.glyph, tint: e.tint })
    }
    var i
    for (i = 0; i < panels.length; ++i) consider(panels[i], "panel", panels[i].id, "")
    for (i = 0; i < general.length; ++i) consider(general[i], "panel", general[i].id, "General")
    for (i = 0; i < nested.length; ++i) consider(nested[i], "panel", nested[i].id, find([].concat(nested[i].under).pop()).title)
    for (i = 0; i < searchOnly.length; ++i) consider(searchOnly[i], "setting", searchOnly[i].panel, searchOnly[i].parent, searchOnly[i].row)
    out.sort(function (a, b) { return a.rank - b.rank || a.order - b.order })
    return out
}
