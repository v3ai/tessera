.pragma library
// Settings-local line glyphs on the 24 x 24 grid (stroke 2, round caps), drawn for this app.
// The Kit icon set has no radio / speaker / battery glyphs; the Kit asks for them in
// docs/core-requests/kit-settings.md. Used through KitIcon { path: Glyphs.path("...") }.
var paths = {
    "wifi": "M3 9.5a13 13 0 0 1 18 0M6 13a8.5 8.5 0 0 1 12 0M9 16.5a4 4 0 0 1 6 0M12 20h.01",
    "bluetooth": "M7 7.5l10 9-5 4.5V3l5 4.5-10 9",
    "mobile": "M5 20v-3.5M10 20v-7M15 20V9M20 20V4",
    "bell": "M6 17v-6a6 6 0 0 1 12 0v6l1.5 2h-15zM10 21.5h4",
    "sound": "M4 9.5v5h3.5l4.5 4v-13l-4.5 4zM15.5 9a4.5 4.5 0 0 1 0 6M18.2 6.3a8.2 8.2 0 0 1 0 11.4",
    "moon": "M19.5 14.5A8 8 0 1 1 9.5 4.5a6.2 6.2 0 0 0 10 10z",
    "display": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 3.5v17M12 3.5a8.5 8.5 0 0 1 0 17z",
    "wallpaper": "M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4M15.5 9h.01",
    "home": "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z",
    "accessibility": "M12 3.2a1.4 1.4 0 1 0 .01 0M5 8l7 1.6L19 8M12 9.6V14M8.5 20.5L12 14l3.5 6.5",
    "lock": "M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3",
    "battery": "M3 8.5h15v7H3zM20.5 11v2M5.5 11.2v1.6M8.5 11.2v1.6",
    "general": "M4 7h9M17 7h3M4 17h3M11 17h9M15 4v6M9 14v6",
    "clock": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 7.5V12l3 2",
    "globe": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM3.5 12h17M12 3.5c3 3 3 14 0 17M12 3.5c-3 3-3 14 0 17",
    "update": "M12 4v10M7.5 10l4.5 4.5 4.5-4.5M5 19h14",
    "info": "M12 3.5a8.5 8.5 0 1 0 0 17 8.5 8.5 0 0 0 0-17zM12 11v5.5M12 7.8h.01",
    "headphones": "M4.5 14v-2a7.5 7.5 0 0 1 15 0v2M4.5 14h3v5h-3zM16.5 14h3v5h-3z",
    "phone": "M8 3.5h8a1.5 1.5 0 0 1 1.5 1.5v14a1.5 1.5 0 0 1-1.5 1.5H8A1.5 1.5 0 0 1 6.5 19V5A1.5 1.5 0 0 1 8 3.5zM10.5 18h3",
    "computer": "M4 5.5h16v10H4zM2.5 19h19",
    "watch": "M8 7h8v10H8zM9.5 7l.5-3h4l.5 3M9.5 17l.5 3h4l.5-3",
    "keyboard": "M3 7h18v10H3zM6.5 10.5h.01M10 10.5h.01M13.5 10.5h.01M17 10.5h.01M7.5 14h9",
    "other": "M7 7.5l10 9-5 4.5V3l5 4.5-10 9",
    "check": "M4 12.5l5 5L20 6.5",
    "lockopen": "M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 6.8-1.2",
    "backspace": "M9 6h11v12H9l-5.5-6zM12.5 9.5l5 5M17.5 9.5l-5 5",
    "textsize": "M3 18l5-12 5 12M4.8 14h6.4M14 18l3.5-8 3.5 8M15.2 15.5h4.6",
    "motion": "M3 12h3.5l2.5-6 4 12 2.5-6H21",
    "haptics": "M9 4h6v16H9zM5.5 8v8M2.5 10v4M18.5 8v8M21.5 10v4",
    "airplane": "M12 3c.8 0 1.3.8 1.3 2v4.5l7 4v2l-7-2v4l2 1.5v1.5L12 20l-3.3.5V19l2-1.5v-4l-7 2v-2l7-4V5c0-1.2.5-2 1.3-2z",
    "storage": "M4 6c0-1.4 3.6-2.5 8-2.5s8 1.1 8 2.5v12c0 1.4-3.6 2.5-8 2.5S4 19.4 4 18zM4 6c0 1.4 3.6 2.5 8 2.5S20 7.4 20 6M4 12c0 1.4 3.6 2.5 8 2.5s8-1.1 8-2.5",
    "apps": "M4.5 7a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M14.5 7a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M4.5 17a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M14.5 17a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0",
    "power": "M12 3v8M7.2 6.3a7.2 7.2 0 1 0 9.6 0",
    "hotspot": "M12 12h.01M8.5 15.5a5 5 0 0 1 0-7M15.5 8.5a5 5 0 0 1 0 7M5.6 18.4a9 9 0 0 1 0-12.8M18.4 5.6a9 9 0 0 1 0 12.8",
    "device": "M8 2.5h8A1.5 1.5 0 0 1 17.5 4v16a1.5 1.5 0 0 1-1.5 1.5H8A1.5 1.5 0 0 1 6.5 20V4A1.5 1.5 0 0 1 8 2.5zM10.5 5h3M11 19h2",
    "package": "M12 3l8 4.2v9.6L12 21l-8-4.2V7.2zM4 7.2l8 4.3 8-4.3M12 11.5V21M8 5.1l8 4.3",
    "face": "M4 8.5V6a2 2 0 0 1 2-2h2.5M15.5 4H18a2 2 0 0 1 2 2v2.5M20 15.5V18a2 2 0 0 1-2 2h-2.5M8.5 20H6a2 2 0 0 1-2-2v-2.5M9 9.5v1M15 9.5v1M12 9.5v3.5h-1M9.5 16a4 4 0 0 0 5 0",
    "vera": "M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4",   // original work: a voice waveform
    "developer": "M8 7l-5 5 5 5M16 7l5 5-5 5M13.5 4.5l-3 15",
    "reset": "M4.5 12a7.5 7.5 0 1 0 2.2-5.3M4.5 4.5v4h4"
}

function path(name) {
    return paths[name] || paths["info"]
}
