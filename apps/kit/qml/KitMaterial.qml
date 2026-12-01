// KitMaterial - the translucent panel surface of floating UI (menus, alerts, action panels,
// popovers, floating sheets): a blur of `source` clipped to the panel's rounded shape plus a
// tint on the GL renderer; an opaque `fallback` colour on the software renderer.
//
//   KitMaterial { anchors.fill: parent; radius: KitTheme.panelRadius; source: windowContent
//                 syncKey: spring.value }   // re-map the blur while the panel moves/scales
//
// Reduce Transparency: the opaque elevated background `solid`, no blur (foundations spec 5.2, 9).
//
// `source` must not be an ancestor of the material (it would sample itself).
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property Item source: null
    property real radius: KitTheme.panelRadius
    property color tint: KitTheme.materialTint
    property color fallback: KitTheme.materialFallback
    // Opaque replacement used with Reduce Transparency.
    property color solid: KitTheme.bg("secondaryGrouped", true)
    // Change this (bind it to the value that moves the panel) to keep the blur aligned.
    property real syncKey: 0
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software && source !== null && !KitTheme.reduceTransparency

    // Panel rectangle in source coordinates (re-evaluated when the panel moves).
    readonly property rect _area: {
        void syncKey; void x; void y; void width; void height
        if (!effects || !source)
            return Qt.rect(0, 0, 0, 0)
        return mapToItem(source, 0, 0, width, height)
    }

    Loader {
        anchors.fill: parent
        active: root.effects && root.visible && root.width > 0 && root.height > 0
        sourceComponent: Item {
            ShaderEffectSource {
                id: capture
                anchors.fill: parent
                sourceItem: root.source
                sourceRect: root._area
                live: true
                visible: false
            }
            Rectangle {
                id: mask
                anchors.fill: parent
                radius: root.radius
                visible: false
                layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent
                source: capture
                blurEnabled: true
                blurMax: 48
                blur: 1.0
                saturation: 0.35
                maskEnabled: true
                maskSource: mask
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: KitTheme.reduceTransparency ? root.solid : root.effects ? root.tint : root.fallback
        antialiasing: true
    }
}
