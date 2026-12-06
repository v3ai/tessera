// Keyboard glyphs: original line drawings on a 24 x 24 grid (Tessera's own work).
// Each entry is a list of {d, fill} strokes; `fill: true` paths are filled as well.
.pragma library

var glyphs = {
    // Shift off: hollow upward arrow (head on a short stem).
    "shift": [{ d: "M12 3.5 L3.8 12 H8.2 V19.5 H15.8 V12 H20.2 Z" }],
    // Shift on: same arrow, filled.
    "shiftOn": [{ d: "M12 3.5 L3.8 12 H8.2 V19.5 H15.8 V12 H20.2 Z", fill: true }],
    // Caps lock: filled, shorter arrow with a bar underneath.
    "capsLock": [{ d: "M12 2.8 L3.8 10.8 H8.2 V16 H15.8 V10.8 H20.2 Z", fill: true },
                 { d: "M8.2 20.2 H15.8" }],
    // Delete: a tag pointing left with a small x inside.
    "delete": [{ d: "M8.6 5 H19.8 A1.8 1.8 0 0 1 21.6 6.8 V17.2 A1.8 1.8 0 0 1 19.8 19 H8.6 L2.4 12 Z" },
               { d: "M11.4 9.2 L16.8 14.8 M16.8 9.2 L11.4 14.8" }],
    "deleteOn": [{ d: "M8.6 5 H19.8 A1.8 1.8 0 0 1 21.6 6.8 V17.2 A1.8 1.8 0 0 1 19.8 19 H8.6 L2.4 12 Z", fill: true },
                 { d: "M11.4 9.2 L16.8 14.8 M16.8 9.2 L11.4 14.8", knockout: true }],
    // Return: down, then left, ending in an arrow head.
    "return": [{ d: "M19.5 4.5 V12.2 A2 2 0 0 1 17.5 14.2 H4.8" },
               { d: "M9 10 L4.8 14.2 L9 18.4" }],
    // Emoji: a round face with two eyes and a smile.
    "emoji": [{ d: "M12 2.8 A9.2 9.2 0 1 0 12.01 2.8 Z" },
              { d: "M9 9.2 V10.6 M15 9.2 V10.6" },
              { d: "M7.8 14.2 Q12 18.6 16.2 14.2" }],
    // Globe: circle, one meridian ellipse, two latitude lines.
    "globe": [{ d: "M12 2.8 A9.2 9.2 0 1 0 12.01 2.8 Z" },
              { d: "M12 2.8 A4.2 9.2 0 1 0 12.01 2.8 Z" },
              { d: "M3.6 8.8 H20.4 M3.6 15.2 H20.4" }],
    // Hide keyboard: a small keyboard above a downward chevron.
    "hide": [{ d: "M3.5 3.5 H20.5 A1.5 1.5 0 0 1 22 5 V13.5 A1.5 1.5 0 0 1 20.5 15 H3.5 A1.5 1.5 0 0 1 2 13.5 V5 A1.5 1.5 0 0 1 3.5 3.5 Z" },
             { d: "M5.6 7 H6.4 M9.1 7 H9.9 M12.6 7 H13.4 M16.1 7 H16.9 M5.6 10.6 H6.4 M8.6 11.4 H15.4 M17.6 10.6 H18.4" },
             { d: "M9 18.6 L12 21.4 L15 18.6" }],

    // Microphone: a capsule on a cradle with a stand.
    "mic": [{ d: "M12 2.6 A3.4 3.4 0 0 1 15.4 6 V11.6 A3.4 3.4 0 0 1 8.6 11.6 V6 A3.4 3.4 0 0 1 12 2.6 Z" },
            { d: "M5.6 11 A6.4 6.4 0 0 0 18.4 11" },
            { d: "M12 17.4 V21.2 M8.6 21.2 H15.4" }],

    // Emoji categories.
    "recent": [{ d: "M12 2.8 A9.2 9.2 0 1 0 12.01 2.8 Z" }, { d: "M12 6.8 V12 L15.6 14.2" }],
    "smileys": [{ d: "M12 2.8 A9.2 9.2 0 1 0 12.01 2.8 Z" }, { d: "M9 9.2 V10.6 M15 9.2 V10.6" },
                { d: "M7.8 14.2 Q12 18.6 16.2 14.2" }],
    "nature": [{ d: "M4.5 19.5 C4.5 10.5 10.5 4.5 19.5 4.5 C19.5 13.5 13.5 19.5 4.5 19.5 Z" },
               { d: "M4.5 19.5 L13 11" }],
    "food": [{ d: "M12 7.5 C8.5 5 4.5 7 4.5 12 C4.5 16.5 7.5 21 10 21 C11 21 11.3 20.4 12 20.4 C12.7 20.4 13 21 14 21 C16.5 21 19.5 16.5 19.5 12 C19.5 7 15.5 5 12 7.5 Z" },
             { d: "M12 7.5 C12 5.5 13 3.8 15 3" }],
    "activity": [{ d: "M12 2.8 A9.2 9.2 0 1 0 12.01 2.8 Z" },
                 { d: "M5.2 5.8 C8.5 8.6 8.5 15.4 5.2 18.2 M18.8 5.8 C15.5 8.6 15.5 15.4 18.8 18.2" }],
    "travel": [{ d: "M4 16.5 V12.5 L6.2 7.2 A1.6 1.6 0 0 1 7.7 6.2 H16.3 A1.6 1.6 0 0 1 17.8 7.2 L20 12.5 V16.5 Z" },
               { d: "M4 12.5 H20 M6.5 16.5 V19 M17.5 16.5 V19 M7.2 14.3 H7.8 M16.2 14.3 H16.8" }],
    "objects": [{ d: "M12 3 A6 6 0 0 0 8.4 13.8 C9.2 14.5 9.5 15.3 9.5 16.3 H14.5 C14.5 15.3 14.8 14.5 15.6 13.8 A6 6 0 0 0 12 3 Z" },
                { d: "M9.8 19 H14.2 M10.6 21.4 H13.4" }],
    "symbols": [{ d: "M12 20 C5 15 3 12 3 8.6 A4.6 4.6 0 0 1 12 6.6 A4.6 4.6 0 0 1 21 8.6 C21 12 19 15 12 20 Z" }],
    "flags": [{ d: "M6 21 V3.8" }, { d: "M6 4.2 H17.5 L15.4 8.4 L17.5 12.6 H6" }]
}

function strokes(name) {
    return glyphs[name] || []
}
