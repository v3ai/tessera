// KbGlyph - one of the keyboard's original line glyphs (KbGlyphs.js), recolourable.
import QtQuick
import QtQuick.Shapes
import "KbGlyphs.js" as Glyphs

Item {
    id: root
    property string name
    property real size: 24
    property color color: KbStyle.keyLabel
    // Colour of "knockout" strokes drawn on top of a filled shape (the x inside the pressed delete).
    property color knockoutColor: KbStyle.keyFill
    property real strokeWidth: 1.75
    implicitWidth: size
    implicitHeight: size

    Repeater {
        model: Glyphs.strokes(root.name)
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
