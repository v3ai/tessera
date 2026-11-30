// ContinuousRect — a rounded rectangle with continuous ("squircle") corners:
// the curvature eases in over ~1.5x the radius instead of jumping from a
// straight edge to a circular arc. Used for widget outlines/highlights.
import QtQuick
import QtQuick.Shapes
import Tessera.Core

Shape {
    id: root
    property real radius: Theme.radius.widget
    property color fillColor: "transparent"
    property color strokeColor: "transparent"
    property real strokeWidth: 0

    // corner extent along each edge and the bezier handle length
    readonly property real k: Math.max(0, Math.min(radius * 1.528665, Math.min(width, height) / 2))
    readonly property real a: k * 0.64

    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
        fillColor: root.fillColor
        strokeColor: root.strokeColor
        strokeWidth: root.strokeWidth
        joinStyle: ShapePath.RoundJoin
        startX: root.k
        startY: 0
        PathLine { x: root.width - root.k; y: 0 }
        PathCubic {
            control1X: root.width - root.k + root.a; control1Y: 0
            control2X: root.width; control2Y: root.k - root.a
            x: root.width; y: root.k
        }
        PathLine { x: root.width; y: root.height - root.k }
        PathCubic {
            control1X: root.width; control1Y: root.height - root.k + root.a
            control2X: root.width - root.k + root.a; control2Y: root.height
            x: root.width - root.k; y: root.height
        }
        PathLine { x: root.k; y: root.height }
        PathCubic {
            control1X: root.k - root.a; control1Y: root.height
            control2X: 0; control2Y: root.height - root.k + root.a
            x: 0; y: root.height - root.k
        }
        PathLine { x: 0; y: root.k }
        PathCubic {
            control1X: 0; control1Y: root.k - root.a
            control2X: root.k - root.a; control2Y: 0
            x: root.k; y: 0
        }
    }
}
