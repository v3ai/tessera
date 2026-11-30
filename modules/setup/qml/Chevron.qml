// Chevron — a small stroked "<" drawn by us (original work), used by the Back button.
import QtQuick
import QtQuick.Shapes
import Tessera.Core

Shape {
    id: root
    property color color: Theme.accent
    property real thickness: 2.6

    implicitWidth: 12
    implicitHeight: 20
    width: implicitWidth
    height: implicitHeight
    antialiasing: true

    ShapePath {
        strokeColor: root.color
        strokeWidth: root.thickness
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        startX: root.width - 2
        startY: 2
        PathLine { x: 2; y: root.height / 2 }
        PathLine { x: root.width - 2; y: root.height - 2 }
    }
}
