// ValueArc - an arc on a tool circle proportional to |amount| (0..1): clockwise from 12 o'clock
// for positive values, counter-clockwise for negative ones.
import QtQuick
import QtQuick.Shapes

Shape {
    id: root
    property real amount: 0
    property color color: "white"
    property real lineWidth: 1.5
    visible: Math.abs(amount) > 0.001
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: root.color
        strokeWidth: root.lineWidth
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc {
            centerX: root.width / 2
            centerY: root.height / 2
            radiusX: root.width / 2 - root.lineWidth / 2
            radiusY: root.height / 2 - root.lineWidth / 2
            startAngle: -90
            sweepAngle: Math.max(-359.9, Math.min(359.9, root.amount * 360))
        }
    }
}
