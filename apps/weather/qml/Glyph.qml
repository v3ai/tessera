// Glyph - KitIcon that also respects an ancestor's clip on the software renderer.
//
// KitIcon draws with a Shape; the software renderer paints Shapes through a render node that
// ignores clip rectangles, so glyphs of scrolled-away hours or stacked cards leaked past their
// card in tests and headless screenshots (spec bug B-W3). With the software renderer this draws
// the same 24 x 24 SVG path into a Canvas (an image node, which is clipped); with GL it is a
// plain KitIcon. Same properties as KitIcon (`name` is not supported: pass a path).
import QtQuick
import Tessera.Kit

Item {
    id: root
    property string path
    property real size: 24
    property color color: KitTheme.label
    property real strokeWidth: 2
    property bool filled: false
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    implicitWidth: size
    implicitHeight: size

    Loader {
        anchors.centerIn: parent
        width: root.size
        height: root.size
        sourceComponent: root.software ? canvasGlyph : shapeGlyph
    }
    Component {
        id: shapeGlyph
        KitIcon {
            path: root.path
            size: root.size
            color: root.color
            strokeWidth: root.strokeWidth
            filled: root.filled
        }
    }
    Component {
        id: canvasGlyph
        Canvas {
            id: canvas
            renderStrategy: Canvas.Immediate
            readonly property var deps: [root.path, root.color, root.strokeWidth, root.filled, root.size]
            onDepsChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                if (root.path === "" || width <= 0)
                    return
                ctx.scale(width / 24, height / 24)
                ctx.lineWidth = root.strokeWidth
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.strokeStyle = root.color
                ctx.fillStyle = root.color
                ctx.path = root.path
                if (root.filled)
                    ctx.fill()
                ctx.stroke()
            }
        }
    }
}
