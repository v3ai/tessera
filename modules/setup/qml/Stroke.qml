// Stroke — a round-capped line segment from (x1,y1) to (x2,y2), built from one rotated
// rounded Rectangle (renders identically on every backend). Original work.
import QtQuick

Rectangle {
    id: root
    property real x1: 0
    property real y1: 0
    property real x2: 0
    property real y2: 0
    property real thickness: 2.6

    readonly property real _len: Math.hypot(x2 - x1, y2 - y1)
    width: _len + thickness
    height: thickness
    radius: thickness / 2
    x: (x1 + x2) / 2 - width / 2
    y: (y1 + y2) / 2 - height / 2
    rotation: Math.atan2(y2 - y1, x2 - x1) * 180 / Math.PI
    antialiasing: true
}
