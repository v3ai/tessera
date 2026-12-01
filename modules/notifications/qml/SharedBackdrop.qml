// SharedBackdrop (private) - one blurred copy of a backdrop item for many materials.
//
// A core Material captures and blurs the part of Backdrops.underlay behind it on
// its own: one capture plus five blur passes per Material, again on every frame in
// which it moves. The Notification Center draws up to a dozen materials (the veil,
// every card, the stacked peeks, the swipe buttons) that all slide with the sheet,
// so opening it cost ~25 offscreen passes per frame. A SharedBackdrop blurs the
// source once (blur 1: regular, thick, overlay); BackdropPatch items then sample it
// at their own position, which costs nothing extra while they move. Only a change of
// the source itself (an animating app or home screen) re-blurs it. The lighter
// ultraThin blur (the small pills) is a second texture from the same capture, made
// only while a visible patch uses it.
//
// The blur is only computed while `active` and effects are available (GL, no
// Reduce Transparency); BackdropPatch falls back to a plain Material otherwise.
import QtQuick
import QtQuick.Effects
import Tessera.Core

Item {
    id: root

    property Item source: Backdrops.underlay
    property bool active: true
    readonly property bool effectsAvailable: !LiveSettings.reduceTransparency
                                             && GraphicsInfo.api !== GraphicsInfo.Software
                                             && GraphicsInfo.api !== GraphicsInfo.Unknown
                                             && source !== null
    readonly property bool ready: active && effectsAvailable
    // Texture provider with the blurred source (1 px per point; it is blurred anyway).
    readonly property Item texture: blurred
    // The second blur amount and its texture (null until a visible patch asks for it).
    readonly property real thinBlur: Theme.materials.ultraThin.blur
    readonly property Item thinTexture: thinUsers > 0 ? thinBlurred : null
    property int thinUsers: 0

    width: source ? source.width : 0
    height: source ? source.height : 0
    enabled: false

    ShaderEffectSource {
        id: capture
        visible: false
        sourceItem: root.ready ? root.source : null
        live: true
        hideSource: false
        width: root.width
        height: root.height
        textureSize: Qt.size(Math.max(1, Math.ceil(width)), Math.max(1, Math.ceil(height)))
        smooth: true
    }

    MultiEffect {
        id: blurred
        objectName: "sharedBackdropBlur"
        visible: false
        width: root.width
        height: root.height
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: Theme.blurMax
        layer.enabled: root.ready
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
    MultiEffect {
        id: thinBlurred
        visible: false
        width: root.width
        height: root.height
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: root.thinBlur
        blurMax: Theme.blurMax
        layer.enabled: root.ready && root.thinUsers > 0
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
}
