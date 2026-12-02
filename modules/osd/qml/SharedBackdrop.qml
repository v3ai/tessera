// SharedBackdrop (private) - one blurred copy of a backdrop item for many materials.
// Same file as Tessera.Notifications' and Tessera.AppLibrary's SharedBackdrop (proposed for core, see
// docs/core-requests/core.md "Shared material backdrops").
//
// A core Material captures and blurs the part of its source behind it on its own:
// one capture plus five blur passes per Material, redone on every frame in which it
// moves. A SharedBackdrop captures the source once and blurs it once per blur
// amount (`blur`, and `secondBlur` while a visible patch uses it); BackdropPatch
// items sample it at their own position, which costs nothing extra while they
// move or scroll. Only a change of the source itself re-blurs, once for all.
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
    // The two blur amounts this backdrop serves (Theme.materials[kind].blur).
    property real blur: 1.0
    property real secondBlur: Theme.materials.ultraThin.blur
    readonly property bool effectsAvailable: !LiveSettings.reduceTransparency
                                             && GraphicsInfo.api !== GraphicsInfo.Software
                                             && GraphicsInfo.api !== GraphicsInfo.Unknown
                                             && source !== null
    readonly property bool ready: active && effectsAvailable
    // Texture providers with the blurred source (1 px per point; it is blurred anyway).
    readonly property Item texture: blurred
    readonly property Item secondTexture: secondBlurred
    // Visible patches using the second blur (BackdropPatch counts itself in and out).
    property int secondUsers: 0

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
        blur: root.blur
        blurMax: Theme.blurMax
        layer.enabled: root.ready
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
    MultiEffect {
        id: secondBlurred
        visible: false
        width: root.width
        height: root.height
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: root.secondBlur
        blurMax: Theme.blurMax
        layer.enabled: root.ready && root.secondUsers > 0
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
}
