// Backdrop - blurred copy of `source` with a tint on top (used behind menus and sheets).
// Software renderer: no blur, the fallback tint alone. Reduce Transparency: an opaque elevated
// background, no blur (foundations spec 5.2, 9).
//   Backdrop { anchors.fill: parent; source: appContent }   // appContent is a SIBLING, never an ancestor
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property Item source: null
    property color tint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.35 : 0.22)
    property color fallbackTint: Qt.rgba(0, 0, 0, KitTheme.dark ? 0.55 : 0.40)
    property real blurAmount: 1.0
    // Opaque replacement used with Reduce Transparency.
    property color solid: KitTheme.bg("secondary", true)
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software && source !== null && !KitTheme.reduceTransparency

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
        active: root.effects && root.visible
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
                    objectName: "backdropCapture"
                    anchors.fill: parent
                    sourceItem: root.source
                    textureSize: root.captureTextureSize
                    live: root.captureLive
                    visible: false          // only feeds the effect below
                }
                MultiEffect {
                    objectName: "backdropBlur"
                    anchors.fill: parent
                    source: capture
                    blurEnabled: true
                    blurMax: root.blurMax
                    blur: root.blurAmount
                    saturation: 0.2
                }
            }
        }
    }
    Rectangle {
        objectName: "backdropTint"
        anchors.fill: parent
        color: KitTheme.reduceTransparency ? root.solid : root.effects ? root.tint : root.fallbackTint
    }
}
