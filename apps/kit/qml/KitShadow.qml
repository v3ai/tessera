// KitShadow - cheap soft drop shadow for capsules and panels (no shader: works on the
// software renderer and costs a few rectangles on the phone GPU). Put it behind the item,
// same geometry: KitShadow { anchors.fill: knob; radius: knob.radius }
//   kind: "thumb" (KitTheme.thumbShadow, two layers) | "panel" (KitTheme.panelShadow)
// hollow: true when the item in front is opaque: every layer is drawn as a ring around the item
// instead of a filled rectangle under it (same pixels; for a sheet-sized panel that is 14
// screen-sized blended fills less per frame).
import QtQuick

Item {
    id: root
    property real radius: 0
    property string kind: "thumb"
    property bool hollow: false
    // Approximates a Gaussian blur by stacked, growing, fading rounded rectangles.
    readonly property real _blur: kind === "panel" ? KitTheme.panelShadow.blur : KitTheme.thumbShadow.blur1
    readonly property real _dy: kind === "panel" ? KitTheme.panelShadow.y : KitTheme.thumbShadow.y1
    readonly property color _c: kind === "panel" ? KitTheme.panelShadow.color : KitTheme.thumbShadow.color1
    readonly property int _layers: kind === "panel" ? 14 : 4

    Repeater {
        model: root._layers
        delegate: Rectangle {
            required property int index
            // spread from 0 (tight core) to blur/2 (outer haze)
            readonly property real spread: root._blur / 2 * (index + 1) / root._layers
            x: -spread
            y: root._dy - spread + root._dy * 0.2 * index / root._layers
            width: root.width + 2 * spread
            height: root.height + 2 * spread
            radius: root.radius + spread
            readonly property color tone: Qt.rgba(root._c.r, root._c.g, root._c.b, root._c.a * (root.kind === "panel" ? 0.55 : 0.75) / root._layers)
            // Hollow: a border wide enough that its hole (inset by the item's radius from every
            // edge, past the layer's offset) lies inside the opaque item.
            color: root.hollow ? "transparent" : tone
            border.width: root.hollow ? 2 * spread + Math.abs(y) + root.radius + 1 : 0
            border.color: tone
            antialiasing: true
        }
    }
    // Contact layer (thumbs only): a crisp, faint edge just below the item.
    Rectangle {
        visible: root.kind === "thumb"
        y: KitTheme.thumbShadow.y2
        width: root.width
        height: root.height
        radius: root.radius
        color: KitTheme.thumbShadow.color2
        antialiasing: true
    }
}
