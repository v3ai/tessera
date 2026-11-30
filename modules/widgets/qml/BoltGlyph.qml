// BoltGlyph — small lightning bolt (original drawing), tinted with `color`.
import QtQuick
import QtQuick.Shapes
import Tessera.Core

Shape {
    id: root
    property color color: Theme.label
    property real size: 14
    implicitWidth: size * 0.62
    implicitHeight: size
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        fillColor: root.color
        strokeColor: "transparent"
        PathPolyline {
            path: [
                Qt.point(root.width * 0.62, 0),
                Qt.point(0, root.height * 0.58),
                Qt.point(root.width * 0.46, root.height * 0.58),
                Qt.point(root.width * 0.30, root.height),
                Qt.point(root.width, root.height * 0.38),
                Qt.point(root.width * 0.52, root.height * 0.38),
                Qt.point(root.width * 0.62, 0)
            ]
        }
    }
}
