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

    // Blur quality (display.blurQuality): "full" captures at device resolution every frame with
    // blurMax 48; "efficient" (default) captures at KitTheme.blurTextureScale texels per point,
    // blurMax <= 32 and only re-captures when the panel moved/resized (after it settles) or on
    // a slow cadence (`refreshInterval`, ms; 0 = never), because what is behind a floating
    // panel is normally static.
    readonly property bool efficient: KitTheme.blurEfficient
    property int refreshInterval: 250
    readonly property size captureTextureSize: efficient ? Qt.size(Math.max(1, Math.ceil(width * KitTheme.blurTextureScale)),
                                                                    Math.max(1, Math.ceil(height * KitTheme.blurTextureScale)))
                                                          : Qt.size(0, 0)
    readonly property int blurMax: efficient ? KitTheme.blurMaxEfficient : 48
    readonly property bool captureLive: !efficient
    readonly property Item captureItem: loader.item ? loader.item.capture : null

    Loader {
        id: loader
        anchors.fill: parent
        active: root.effects && root.visible && root.width > 0 && root.height > 0
        sourceComponent: Item {
            property alias capture: capture
            ShaderEffectSource {
                id: capture
                objectName: "kitMaterialCapture"
                anchors.fill: parent
                sourceItem: root.source
                sourceRect: root._area
                textureSize: root.captureTextureSize
                live: root.captureLive
                visible: false
                Component.onCompleted: if (!live) scheduleUpdate()
            }
            // efficient: re-capture once the panel stops moving, and now and then in case the
            // content behind it animates
            Connections {
                target: root
                enabled: !root.captureLive
                function on_AreaChanged() { settle.restart() }
            }
            Timer { id: settle; interval: 90; onTriggered: capture.scheduleUpdate() }
            Timer {
                interval: Math.max(50, root.refreshInterval)
                running: !root.captureLive && root.refreshInterval > 0 && root.visible
                repeat: true
                onTriggered: capture.scheduleUpdate()
            }
            Rectangle {
                id: mask
                anchors.fill: parent
                radius: root.radius
                visible: false
                layer.enabled: true
                layer.textureSize: root.captureTextureSize
            }
            MultiEffect {
                anchors.fill: parent
                source: capture
                blurEnabled: true
                blurMax: root.blurMax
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
