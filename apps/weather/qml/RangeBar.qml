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
    readonly property real x1: Math.max(x0 + height * 0.5, (hi - from) / span * width)

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 5
        radius: 2.5
        color: Qt.rgba(1, 1, 1, 0.22)
    }
    Rectangle {
        id: fill
        objectName: "rangeFill"
        anchors.verticalCenter: parent.verticalCenter
        x: bar.x0
        width: bar.x1 - bar.x0
        height: 5
        radius: 2.5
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
        width: 9
        height: 9
        radius: 4.5
        color: "white"
        border.width: 1.5
        border.color: Qt.rgba(0, 0, 0, 0.25)
    }
}
