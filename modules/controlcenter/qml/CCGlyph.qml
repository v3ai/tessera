// CCGlyph - a tinted monochrome glyph for Control Center.
// `name` is either one of this module's own SVGs (assets/<name>.svg, served by
// the CCGlyphs provider) or a freedesktop icon name (core icon provider).
import QtQuick
import Tessera.Core

Item {
    id: root
    property string name
    property color color: Theme.tileGlyphOff
    property real size: Theme.iconSize.tileGlyph
    readonly property bool ready: img.status === Image.Ready
    readonly property bool bundled: name.length > 0 && CCGlyphs.has(name)

    implicitWidth: size
    implicitHeight: size

    Image {
        id: img
        objectName: "glyphImage"
        anchors.fill: parent
        source: root.name.length === 0 ? ""
            : root.bundled ? CCGlyphs.url(root.name, root.color)
            : "image://tessera/icon/" + root.name + "?color=" + String(root.color).substring(1)
        sourceSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio), Math.ceil(root.height * Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
}
