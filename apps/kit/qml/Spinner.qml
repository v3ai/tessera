// Spinner - activity indicator.
import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property bool running: true
    property real size: 20
    property color color: KitTheme.secondaryLabel
    implicitWidth: size
    implicitHeight: size
    visible: running

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.color
            strokeWidth: Math.max(2, root.size / 10)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.size / 2
                centerY: root.size / 2
                radiusX: root.size / 2 - Math.max(2, root.size / 10)
                radiusY: radiusX
                startAngle: -90
                sweepAngle: 270
            }
        }
        RotationAnimator on rotation {
            running: root.running && root.visible
            from: 0
            to: 360
            duration: 900
            loops: Animation.Infinite
        }
    }
}
