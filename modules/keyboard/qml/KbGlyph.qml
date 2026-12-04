// KbGlyph - one of the keyboard's original line glyphs (KbGlyphs.js), recolourable.
//
// Every glyph an instance has shown stays built and is switched by opacity: the delete key
// changes glyph on every press and the shift key with every sentence, and building a glyph
// means new Shape items whose outlines are triangulated on the GUI thread.
import QtQuick
import QtQuick.Shapes
import "KbGlyphs.js" as Glyphs

Item {
    id: root
    property string name
    // Glyph names to build up front (the other looks of a key that changes while typing).
    property var preload: []
    property real size: 24
    property color color: KbStyle.keyLabel
    // Colour of "knockout" strokes drawn on top of a filled shape (the x inside the pressed delete).
    property color knockoutColor: KbStyle.keyFill
    property real strokeWidth: 1.75
    implicitWidth: size
    implicitHeight: size

    function _build(n: var): void {
        if (n === "" || Glyphs.strokes(n).length === 0)
            return
        for (var i = 0; i < built.count; ++i)
            if (built.get(i).glyph === n)
                return
        built.append({ glyph: n })
    }
    function _buildAll(): void {
        for (var i = 0; i < preload.length; ++i)
            _build(preload[i])
        _build(name)
    }
    onNameChanged: _build(name)
    onPreloadChanged: _buildAll()
    Component.onCompleted: _buildAll()

    ListModel { id: built }
    Repeater {
        model: built
        Item {
            id: variant
            required property string glyph
            anchors.fill: parent
            // Not `visible`: a Shape that becomes visible rebuilds its geometry.
            opacity: glyph === root.name ? 1 : 0
            Repeater {
                model: Glyphs.strokes(variant.glyph)
                Shape {
                    required property var modelData
                    width: 24
                    height: 24
                    anchors.centerIn: parent
                    scale: root.size / 24
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: modelData.knockout ? root.knockoutColor : root.color
                        strokeWidth: root.strokeWidth
                        fillColor: modelData.fill ? root.color : "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: modelData.d }
                    }
                }
            }
        }
    }
}
