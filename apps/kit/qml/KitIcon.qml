// KitIcon - original line icon (see KitIcons.js for the names), recolourable, crisp at any size.
//   KitIcon { name: "chevron-right"; size: 20; color: KitTheme.tertiaryLabel }
import QtQuick
import QtQuick.Shapes
import "KitIcons.js" as Icons

Item {
    id: root
    property string name: "info"
    property string path          // raw 24x24 SVG path data; wins over name (app-local glyphs)
    property real size: 24
    property color color: KitTheme.label
    property real strokeWidth: 2          // in the 24 unit grid
    property bool filled: false
    implicitWidth: size
    implicitHeight: size

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: root.size / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.color
            strokeWidth: root.strokeWidth
            fillColor: root.filled ? root.color : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.path !== "" ? root.path : Icons.path(root.name) }
        }
    }
}
