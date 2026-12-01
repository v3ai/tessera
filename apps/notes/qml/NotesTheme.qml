pragma Singleton
import QtQuick
import Tessera.Kit

// Notes' own tint (local until the Kit has a settable per-app tint, kit-notes request 9).
// Glyphs, checklist circles, bullets and the caret use the yellow; bar-button text uses a
// darker yellow in light mode so it keeps >= 3:1 contrast on white.
QtObject {
    readonly property color tint: KitTheme.yellow
    readonly property color barTint: KitTheme.dark ? KitTheme.yellow : "#C99A00"
    // Glyphs on a tint fill (format toggles): yellow is too light for white glyphs.
    readonly property color tintLabel: Qt.rgba(0, 0, 0, 0.85)
    // Text selection: a translucent tint wash behind label-coloured text.
    readonly property color selection: Qt.rgba(tint.r, tint.g, tint.b, KitTheme.dark ? 0.45 : 0.38)

    // Original 24 x 24 glyphs (stroke 2) for the bottom toolbars.
    readonly property string composeGlyph: "M11 4.5H6a1.5 1.5 0 0 0-1.5 1.5v12A1.5 1.5 0 0 0 6 19.5h12a1.5 1.5 0 0 0 1.5-1.5v-5M17.5 3.5l3 3-8.5 8.5-4 1 1-4z"
    readonly property string newFolderGlyph: "M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM12 10v6M9 13h6"
}
