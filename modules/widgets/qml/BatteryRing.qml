// BatteryRing — a circular gauge. `value` 0..1 sweeps clockwise from 12 o'clock
// on a spring; children are centred inside (glyph, percentage).
import QtQuick
import QtQuick.Shapes
import Tessera.Core

Item {
    id: root
    property real value: 0
    property color color: Theme.green
    property real lineWidth: Math.max(4, width * 0.11)
    default property alias content: center.data
    // swept value after the spring (for tests)
    readonly property real shown: _shown

    property real _shown: value
    Behavior on _shown { SpringBehavior { preset: Motion.smooth } }

    implicitWidth: 64
    implicitHeight: 64

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        ShapePath {
            strokeColor: Qt.rgba(root.color.r, root.color.g, root.color.b, ShellState.darkMode ? 0.28 : 0.22)
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.width / 2; centerY: root.height / 2
                radiusX: (root.width - root.lineWidth) / 2; radiusY: radiusX
                startAngle: -90; sweepAngle: 359.9
            }
        }
        ShapePath {
            strokeColor: root.value > 0.005 ? root.color : "transparent"
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.width / 2; centerY: root.height / 2
                radiusX: (root.width - root.lineWidth) / 2; radiusY: radiusX
                startAngle: -90; sweepAngle: Math.max(0.1, 359.9 * Math.min(1, Math.max(0, root._shown)))
            }
        }
    }
    Item { id: center; anchors.fill: parent }
}
