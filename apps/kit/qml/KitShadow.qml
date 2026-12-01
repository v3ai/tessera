// KitShadow - cheap soft drop shadow for capsules and panels (no shader: works on the
// software renderer and costs a few rectangles on the phone GPU). Put it behind the item,
// same geometry: KitShadow { anchors.fill: knob; radius: knob.radius }
//   kind: "thumb" (KitTheme.thumbShadow, two layers) | "panel" (KitTheme.panelShadow)
import QtQuick

Item {
    id: root
    property real radius: 0
    property string kind: "thumb"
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
            color: Qt.rgba(root._c.r, root._c.g, root._c.b, root._c.a * (root.kind === "panel" ? 0.55 : 0.75) / root._layers)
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
