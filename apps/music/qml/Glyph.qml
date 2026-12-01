import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// One of the app-local glyphs (Glyphs.js), or any KitIcon name when it is not one of ours.
KitIcon {
    property string glyph
    name: glyph
    path: Glyphs.path(glyph)
    filled: Glyphs.solid(glyph)
    strokeWidth: filled ? 1.6 : 2
}
