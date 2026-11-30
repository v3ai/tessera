.pragma library
// The map of Settings: every panel with its page, glyph and tint, plus finer-grained search targets
// ("Brightness" lives on the Display page). Panel ids are the tessera-settings:// names.

var panels = [
    { id: "wifi",          title: "Wi-Fi",                page: "WifiPage.qml",          glyph: "wifi",          tint: "blue",   keywords: "wireless network internet join password known networks forget" },
    { id: "bluetooth",     title: "Bluetooth",            page: "BluetoothPage.qml",     glyph: "bluetooth",     tint: "blue",   keywords: "wireless headphones pair devices speaker" },
    { id: "mobile",        title: "Mobile Data",          page: "MobilePage.qml",        glyph: "mobile",        tint: "green",  keywords: "cellular sim pin carrier data roaming signal" },
    { id: "notifications", title: "Notifications",        page: "NotificationsPage.qml", glyph: "bell",          tint: "red",    keywords: "alerts banners sounds allow apps" },
    { id: "sound",         title: "Sounds & Haptics",     page: "SoundPage.qml",         glyph: "sound",         tint: "pink",   keywords: "volume ringtone ringer keyboard clicks vibration haptics" },
    { id: "focus",         title: "Focus",                page: "FocusPage.qml",         glyph: "moon",          tint: "indigo", keywords: "do not disturb quiet silence schedule calls" },
    { id: "general",       title: "General",              page: "GeneralPage.qml",       glyph: "general",       tint: "gray",   keywords: "about software update date time language region" },
    { id: "display",       title: "Display & Brightness", page: "DisplayPage.qml",       glyph: "display",       tint: "blue",   keywords: "dark light appearance automatic brightness text size auto-lock screen timeout" },
    { id: "wallpaper",     title: "Wallpaper",            page: "WallpaperPage.qml",     glyph: "wallpaper",     tint: "teal",   keywords: "background lock screen home screen picture" },
    { id: "home",          title: "Home Screen",          page: "HomeScreenPage.qml",    glyph: "home",          tint: "indigo", keywords: "icons labels badges app library dock" },
    { id: "accessibility", title: "Accessibility",        page: "AccessibilityPage.qml", glyph: "accessibility", tint: "blue",   keywords: "reduce motion larger text bold contrast" },
    { id: "passcode",      title: "Passcode",             page: "PasscodePage.qml",      glyph: "lock",          tint: "green",  keywords: "security pin code lock privacy unlock" },
    { id: "battery",       title: "Battery",              page: "BatteryPage.qml",       glyph: "battery",       tint: "green",  keywords: "power low power mode charge level usage" }
]

// Pages that live below General (reached by their own deep link as well).
var general = [
    { id: "about",    title: "About",             page: "AboutPage.qml",    glyph: "info",   tint: "gray",   keywords: "device model storage imei version name serial" },
    { id: "update",   title: "Software Update",   page: "UpdatePage.qml",   glyph: "update", tint: "gray",   keywords: "upgrade version check" },
    { id: "datetime", title: "Date & Time",       page: "DateTimePage.qml", glyph: "clock",  tint: "blue",   keywords: "clock 24-hour time zone" },
    { id: "language", title: "Language & Region", page: "LanguagePage.qml", glyph: "globe",  tint: "indigo", keywords: "locale english format" }
]

// Deep-link aliases: tessera-settings:privacy, ...:storage.
var aliases = { privacy: "passcode", storage: "about", sounds: "sound", dnd: "focus", "do-not-disturb": "focus", cellular: "mobile",
                brightness: "display", appearance: "display", "software-update": "update", language: "language" }

var searchOnly = [
    { title: "Brightness",        parent: "Display & Brightness", panel: "display",       glyph: "display",       tint: "blue",   keywords: "dim screen light" },
    { title: "Text Size",         parent: "Display & Brightness", panel: "display",       glyph: "display",       tint: "blue",   keywords: "font larger smaller" },
    { title: "Auto-Lock",         parent: "Display & Brightness", panel: "display",       glyph: "display",       tint: "blue",   keywords: "screen timeout sleep" },
    { title: "Dark Mode",         parent: "Display & Brightness", panel: "display",       glyph: "display",       tint: "blue",   keywords: "appearance night theme" },
    { title: "Reduce Motion",     parent: "Accessibility",        panel: "accessibility", glyph: "accessibility", tint: "blue",   keywords: "animations springs" },
    { title: "Low Power Mode",    parent: "Battery",              panel: "battery",       glyph: "battery",       tint: "green",  keywords: "save power" },
    { title: "Do Not Disturb",    parent: "Focus",                panel: "focus",         glyph: "moon",          tint: "indigo", keywords: "silence quiet" },
    { title: "Ringtone",          parent: "Sounds & Haptics",     panel: "sound",         glyph: "sound",         tint: "pink",   keywords: "tone call" },
    { title: "Keyboard Clicks",   parent: "Sounds & Haptics",     panel: "sound",         glyph: "sound",         tint: "pink",   keywords: "typing sound" },
    { title: "SIM PIN",           parent: "Mobile Data",          panel: "mobile",        glyph: "mobile",        tint: "green",  keywords: "card lock" },
    { title: "Known Networks",    parent: "Wi-Fi",                panel: "wifi",          glyph: "wifi",          tint: "blue",   keywords: "saved forget" },
    { title: "Change Passcode",   parent: "Passcode",             panel: "passcode",      glyph: "lock",          tint: "green",  keywords: "pin code" },
    { title: "IMEI",              parent: "About",                panel: "about",         glyph: "info",          tint: "gray",   keywords: "modem serial" },
    { title: "Storage",           parent: "About",                panel: "about",         glyph: "info",          tint: "gray",   keywords: "space disk free" }
]

function find(id) {
    id = aliases[id] || id
    for (var i = 0; i < panels.length; ++i)
        if (panels[i].id === id) return panels[i]
    for (var j = 0; j < general.length; ++j)
        if (general[j].id === id) return general[j]
    return null
}

function isPanel(id) { return find(id) !== null }

// Results for the search field: panels, General pages and the finer targets, best first.
function search(text) {
    var q = text.trim().toLowerCase()
    if (q === "") return []
    var out = []
    function consider(e, panelId, parentTitle) {
        var title = e.title.toLowerCase()
        var rank = title.indexOf(q) === 0 ? 0 : (title.indexOf(q) >= 0 ? 1 : ((e.keywords || "").indexOf(q) >= 0 ? 2 : 9))
        if (rank < 9)
            out.push({ rank: rank, title: e.title, parent: parentTitle || "", panel: panelId, glyph: e.glyph, tint: e.tint })
    }
    var i
    for (i = 0; i < panels.length; ++i) consider(panels[i], panels[i].id, "")
    for (i = 0; i < general.length; ++i) consider(general[i], general[i].id, "General")
    for (i = 0; i < searchOnly.length; ++i) consider(searchOnly[i], searchOnly[i].panel, searchOnly[i].parent)
    out.sort(function (a, b) { return a.rank - b.rank })
    return out
}
