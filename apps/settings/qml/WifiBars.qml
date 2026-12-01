import QtQuick
import QtQuick.Shapes
import Tessera.Kit

// Wi-Fi signal glyph: a dot and three arcs; the filled count follows the strength bucket
// (>= 67 %: 3, >= 34 %: 2, else 1). Unfilled arcs use the tertiary label colour. Original drawing.
//   WifiBars { strength: 72 }
Item {
    id: bars
    property int strength: 0
    property color color: KitTheme.label
    readonly property int level: strength >= 67 ? 3 : (strength >= 34 ? 2 : 1)

    implicitWidth: 20
    implicitHeight: 15
    Accessible.role: Accessible.Indicator
    Accessible.name: level === 3 ? "Strong signal" : (level === 2 ? "Fair signal" : "Weak signal")

    // Arcs centred on the dot at the bottom middle; radius grows per level.
    readonly property real cx: width / 2
    readonly property real cy: height - 1.6

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: bars.color
            strokeColor: "transparent"
            PathAngleArc { centerX: bars.cx; centerY: bars.cy; radiusX: 1.7; radiusY: 1.7; startAngle: 0; sweepAngle: 360 }
        }
    }
    Repeater {
        model: 3
        delegate: Shape {
            required property int index
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: index < bars.level ? bars.color : KitTheme.tertiaryLabel
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: bars.cx
                    centerY: bars.cy
                    radiusX: 4.6 + index * 4.2
                    radiusY: 4.6 + index * 4.2
                    startAngle: -135
                    sweepAngle: 90
                }
            }
        }
    }
}
