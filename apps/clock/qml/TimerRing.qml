// TimerRing - circular progress: a track and an arc that shrinks clockwise from 12 o'clock.
//   TimerRing { size: 76; progress: 0.6 }   // 1 = full, 0 = empty
import QtQuick
import QtQuick.Shapes
import Tessera.Kit

Item {
    id: root
    property real size: 76
    property real progress: 1
    property real lineWidth: 5
    property color tint: KitTheme.orange
    default property alias content: inner.data

    width: size
    height: size

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: KitTheme.tertiaryFill
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: root.size / 2 - root.lineWidth / 2
                radiusY: radiusX
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.tint
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: root.size / 2 - root.lineWidth / 2
                radiusY: radiusX
                startAngle: -90
                sweepAngle: 359.9 * Math.max(0, Math.min(1, root.progress))
            }
        }
    }
    Item {
        id: inner
        anchors.fill: parent
    }
}
