// RangeBar - the capsule of a daily temperature range inside the range of the whole forecast,
// coloured by temperature. `current` (optional) draws a dot on the bar.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Item {
    id: bar
    property real lo: 0
    property real hi: 10
    property real from: 0                // span of the whole track
    property real to: 20
    property var current: undefined      // number or undefined
    implicitHeight: 16
    readonly property real span: Math.max(1, to - from)
    readonly property real x0: (lo - from) / span * width
    readonly property real minSegment: 8
    readonly property real x1: Math.max(x0 + minSegment, (hi - from) / span * width)
    readonly property real thickness: 4

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: bar.thickness
        radius: height / 2
        color: Sky.trackColor
    }
    Rectangle {
        id: fill
        objectName: "rangeFill"
        anchors.verticalCenter: parent.verticalCenter
        x: bar.x0
        width: Math.min(bar.width - x, bar.x1 - bar.x0)
        height: bar.thickness
        radius: height / 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Sky.tempColor(bar.lo) }
            GradientStop { position: 0.5; color: Sky.tempColor((bar.lo + bar.hi) / 2) }
            GradientStop { position: 1.0; color: Sky.tempColor(bar.hi) }
        }
    }
    Rectangle {
        visible: bar.current !== undefined && bar.current !== null
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min(bar.width - width, (bar.current - bar.from) / bar.span * bar.width - width / 2))
        width: 7 + 2 * 2
        height: width
        radius: width / 2
        color: Sky.ink
        border.width: 2
        border.color: Sky.ringColor
    }
}
