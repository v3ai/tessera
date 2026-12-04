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

    // Panel rectangle in source coordinates (re-evaluated when the panel moves). The dependencies
    // must really be used: a bare `void x;` statement is optimised away by the QML compiler, which
    // left this rect stale (an Alert's blur sampled a spot outside the window, so no blur showed).
    readonly property rect _area: {
        const dep = syncKey + x + y + width + height + (visible ? 1 : 0)
        if (!effects || !source || isNaN(dep))
            return Qt.rect(0, 0, 0, 0)
        return mapToItem(source, 0, 0, width, height)
    }

    // Blur quality (display.blurQuality): "full" captures at device resolution, blurMax 48.
    // "efficient" (default) captures at KitTheme.blurTextureScale texels per point and runs the
    // blur passes on a proxy item `blurScale` times the size (blurMax scaled by the same factor, so
    // the radius in points is full's 48). The capture is live like full's: a live layer only
    // re-renders when what is behind the panel (or the panel's rectangle) changes, so an open
    // alert costs 0 frames/s while nothing moves behind it.
    readonly property bool efficient: KitTheme.blurEfficient
    readonly property real blurScale: efficient ? KitTheme.blurProxyScale(Screen.devicePixelRatio) : 1
    readonly property size captureTextureSize: efficient ? Qt.size(Math.max(1, Math.ceil(width * KitTheme.blurTextureScale)),
                                                                    Math.max(1, Math.ceil(height * KitTheme.blurTextureScale)))
                                                          : Qt.size(0, 0)
    readonly property real blurMax: efficient ? KitTheme.blurProxyMax(blurScale) : KitTheme.blurMaxFull
    readonly property bool captureLive: true
    readonly property Item captureItem: loader.item ? loader.item.capture : null
    readonly property Item proxyItem: loader.item ? loader.item.proxy : null

    Loader {
        id: loader
        anchors.fill: parent
        active: root.effects && root.visible && root.width > 0 && root.height > 0
        sourceComponent: Item {
            property alias capture: capture
            property alias proxy: proxy
            // efficient: the capture, the mask and the blur levels all live on a proxy item
            // `blurScale` times the panel's size, scaled back up: MultiEffect sizes its levels from
            // the item size in points, so this is what makes the passes cheap, not just the capture.
            Item {
                id: proxy
                width: parent.width * root.blurScale
                height: parent.height * root.blurScale
                scale: 1 / root.blurScale
                transformOrigin: Item.TopLeft
                ShaderEffectSource {
                    id: capture
                    objectName: "kitMaterialCapture"
                    anchors.fill: parent
                    sourceItem: root.source
                    sourceRect: root._area
                    textureSize: root.captureTextureSize
                    live: root.captureLive
                    visible: false
                }
                Rectangle {
                    id: mask
                    anchors.fill: parent
                    radius: root.radius * root.blurScale
                    visible: false
                    layer.enabled: true
                    layer.textureSize: Qt.size(Math.max(1, Math.ceil(root.width * Screen.devicePixelRatio)), Math.max(1, Math.ceil(root.height * Screen.devicePixelRatio)))
                }
                MultiEffect {
                    objectName: "kitMaterialBlur"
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
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: KitTheme.reduceTransparency ? root.solid : root.effects ? root.tint : root.fallback
        antialiasing: true
    }
}
