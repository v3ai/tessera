// Checkmark — stroked tick drawn by us (original work).
import QtQuick
import QtQuick.Shapes
import Tessera.Core

Shape {
    id: root
    property color color: Theme.accent
    property real thickness: 2.6

    implicitWidth: 18
    implicitHeight: 14
    width: implicitWidth
    height: implicitHeight
    antialiasing: true

    ShapePath {
        strokeColor: root.color
        strokeWidth: root.thickness
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        startX: 2
        startY: root.height * 0.55
        PathLine { x: root.width * 0.38; y: root.height - 2 }
        PathLine { x: root.width - 2; y: 2 }
    }
}
