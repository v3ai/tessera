import QtQuick
import QtQuick.Shapes
import Tessera.Kit
import "Glyphs.js" as Glyphs

// A ListRow with a coloured glyph tile drawn from the Settings-local glyph set.
//   SRow { glyph: "wifi"; tint: KitTheme.blue; title: "Wi-Fi"; value: "Home"; chevron: true }
ListRow {
    id: row
    property string glyph
    property color tint: KitTheme.blue
    // Alternative to a glyph: an app tile showing the app's own icon file, or its initial.
    property string letter
    property url iconSource
    readonly property bool _tile: glyph !== "" || letter !== "" || iconSource.toString() !== ""

    // Reserves the tile's space in the title column; the Kit's own glyph is covered below.
    iconName: _tile ? "info" : ""

    Rectangle {
        parent: row
        visible: row._tile
        x: KitTheme.margin
        y: (row.height - height) / 2
        width: KitTheme.iconTile
        height: KitTheme.iconTile
        radius: 7
        color: row.tint
        Image {
            visible: row.iconSource.toString() !== ""
            anchors.fill: parent
            source: row.iconSource
            sourceSize: Qt.size(width * 2, height * 2)
            fillMode: Image.PreserveAspectCrop
        }
        // App icons are full-bleed squares: round their corners by covering them with the row colour
        // (works on the software renderer, unlike a layer mask).
        Shape {
            visible: row.iconSource.toString() !== ""
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: KitTheme.groupedRowBackground
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                PathRectangle { x: -0.5; y: -0.5; width: KitTheme.iconTile + 1; height: KitTheme.iconTile + 1 }
                PathRectangle { x: 0; y: 0; width: KitTheme.iconTile; height: KitTheme.iconTile; radius: 7 }
            }
        }
        KitText {
            visible: row.glyph === "" && row.iconSource.toString() === ""
            anchors.centerIn: parent
            text: row.letter
            font.pixelSize: KitTheme.headline.pixelSize
            font.weight: Font.DemiBold
            color: "#FFFFFF"
        }
        KitIcon {
            visible: row.glyph !== ""
            anchors.centerIn: parent
            path: Glyphs.path(row.glyph)
            size: 18
            strokeWidth: 1.9
            color: "#FFFFFF"
        }
    }
}
