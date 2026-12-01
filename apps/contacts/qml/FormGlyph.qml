import QtQuick
import QtQuick.Shapes
import Tessera.Kit

// Line glyph for the edit form. Same look and path data as KitIcon, but drawn with the geometry
// renderer: KitIcon's curve renderer ignores an ancestor's clip, so icons scrolled out of the
// form would paint over the sheet header (core request kit-contacts #3). The form used to work
// around that with a layer, which renders black on the software renderer.
//   FormGlyph { name: "minus"; size: 14; color: KitTheme.onAccent }
Item {
    id: root
    property string name: "plus"
    property real size: 24
    property color color: KitTheme.label
    property real strokeWidth: 2

    readonly property var _paths: ({
        "plus": "M12 4v16M4 12h16",
        "minus": "M5 12h14",
        "xmark": "M6 6l12 12M18 6L6 18",
        "chevron-down": "M5 9l7 7 7-7",
        "chevron-right": "M9 5l7 7-7 7",
        "check": "M4 12.5l5 5L20 6.5"
    })

    implicitWidth: size
    implicitHeight: size

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: root.size / 24
        preferredRendererType: Shape.GeometryRenderer
        ShapePath {
            strokeColor: root.color
            strokeWidth: root.strokeWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root._paths[root.name] || root._paths["plus"] }
        }
    }
}
