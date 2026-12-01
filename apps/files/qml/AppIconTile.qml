import QtQuick
import Tessera.Kit

// An app's icon in a row tile: its own icon file when the theme has one, else a tinted tile with
// the first letter of its name (the colour follows the name, so it stays the same everywhere).
Item {
    id: tile
    property string name
    property string source
    readonly property var _colors: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink,
                                    KitTheme.teal, KitTheme.indigo, KitTheme.purple, KitTheme.red]
    function _hash(s) {
        let h = 0
        for (let i = 0; i < s.length; ++i)
            h = (h * 31 + s.charCodeAt(i)) % 9973
        return h
    }
    width: KitTheme.iconTile
    height: KitTheme.iconTile

    ContinuousRect {
        anchors.fill: parent
        radius: KitTheme.radius.iconTile
        color: icon.status === Image.Ready ? KitTheme.bg("secondaryGrouped", tile.Elevation.elevated)
                                           : tile._colors[tile._hash(tile.name) % tile._colors.length]
        KitText {
            anchors.centerIn: parent
            visible: icon.status !== Image.Ready
            text: tile.name !== "" ? tile.name.charAt(0).toUpperCase() : "?"
            color: KitTheme.foregroundOn(parent.color)
            font.family: KitTheme.fontFamily
            font.pixelSize: Math.round(tile.height * 0.55)
            font.weight: Font.DemiBold
        }
    }
    Image {
        id: icon
        anchors.fill: parent
        source: tile.source
        sourceSize: Qt.size(tile.width * 2, tile.height * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        visible: status === Image.Ready
    }
}
