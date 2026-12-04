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

    // Blur quality (display.blurQuality), see KitMaterial: efficient = 0.5 texels per point,
    // blurMax <= 32, no per-frame re-capture (once when shown, after a resize, and on a slow
    // cadence); full = device resolution, live, blurMax 48.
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
        active: root.effects && root.visible
        sourceComponent: Item {
            property alias capture: capture
            ShaderEffectSource {
                id: capture
                objectName: "backdropCapture"
                anchors.fill: parent
                sourceItem: root.source
                textureSize: root.captureTextureSize
                live: root.captureLive
                visible: false          // only feeds the effect below
                Component.onCompleted: if (!live) scheduleUpdate()
            }
            Connections {
                target: root
                enabled: !root.captureLive
                function onWidthChanged() { settle.restart() }
                function onHeightChanged() { settle.restart() }
            }
            Timer { id: settle; interval: 90; onTriggered: capture.scheduleUpdate() }
            Timer {
                interval: Math.max(50, root.refreshInterval)
                running: !root.captureLive && root.refreshInterval > 0 && root.visible
                repeat: true
                onTriggered: capture.scheduleUpdate()
            }
            MultiEffect {
                anchors.fill: parent
                source: capture
                blurEnabled: true
                blurMax: root.blurMax
                blur: root.blurAmount
                saturation: 0.2
            }
        }
    }
    Rectangle {
        objectName: "backdropTint"
        anchors.fill: parent
        color: KitTheme.reduceTransparency ? root.solid : root.effects ? root.tint : root.fallbackTint
    }
}
