import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// A ListRow with a coloured glyph tile drawn from the Settings-local glyph set.
//   SRow { glyph: "wifi"; tint: KitTheme.blue; title: "Wi-Fi"; value: "Home"; chevron: true }
ListRow {
    id: row
    property string glyph
    property color tint: KitTheme.blue

    // Reserves the tile's space in the title column; the Kit's own glyph is covered below.
    iconName: glyph !== "" ? "info" : ""

    Rectangle {
        parent: row
        visible: row.glyph !== ""
        x: KitTheme.margin
        y: (row.height - height) / 2
        width: KitTheme.iconTile
        height: KitTheme.iconTile
        radius: 7
        color: row.tint
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.path(row.glyph)
            size: 18
            strokeWidth: 1.9
            color: "#FFFFFF"
        }
    }
}
