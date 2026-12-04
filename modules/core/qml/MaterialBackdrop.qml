// MaterialBackdrop - one blurred copy of a backdrop item for many Materials.
//
//   MaterialBackdrop { id: glass; source: Backdrops.underlay; active: panel.visible }
//   Material { backdrop: glass; kind: "regular"; radius: 13; anchors.fill: parent }
//
// A plain Material captures and blurs the part of its source behind it on its own: one
// capture plus the blur passes per Material, redone on every frame in which it moves. A
// MaterialBackdrop captures the source once and blurs it once per blur amount (`blur`, and
// `secondBlur` while a visible Material uses it); Materials with `backdrop` set sample it at
// their own position in one shader pass, which costs nothing extra while they move or
// scroll. Only a change of the source itself re-blurs, once for all of them.
//
// The blur is only computed while `active` and effects are available (GL, no Reduce
// Transparency); otherwise, and for kinds whose blur is neither amount, the Materials
// blur on their own as usual.
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property Item source: Backdrops.underlay
    property bool active: true
    // false: the source is captured once each time the backdrop becomes active (and on
    // refresh()), not whenever it changes. For a veil that fades in over a scene which only
    // changes because of that fade.
    property bool live: true
    function refresh(): void { _grab() }
    // Blur Quality "efficient": the underlay is a snapshot, grabbed when this becomes ready, its
    // source or size changes, and on Backdrops.invalidateUnderlay() (windows, page, appearance,
    // wallpaper). There is no timer: a static screen behind an open veil renders nothing.
    // `live: false` grabs the same way, for any source. grabSerial counts the grabs asked for.
    readonly property bool snapshot: Theme.blurSnapshot && source === Backdrops.underlay
    readonly property bool grabsOnce: snapshot || !live
    property int grabSerial: 0
    function _grab(): void { ++grabSerial; capture.scheduleUpdate() }
    function _grabIfReady(): void { if (ready && ((Theme.blurSnapshot && source === Backdrops.underlay) || !live)) _grab() }
    onReadyChanged: _grabIfReady()
    onSourceChanged: _grabIfReady()
    onWidthChanged: _grabIfReady()
    onHeightChanged: _grabIfReady()
    Connections {
        target: Backdrops
        enabled: root.ready && root.snapshot
        function onUnderlayInvalidated() { root._grab() }
    }
    // The two blur amounts this backdrop serves (Theme.materials[kind].blur).
    property real blur: 1.0
    property real secondBlur: Theme.materials.ultraThin.blur
    readonly property bool effectsAvailable: !LiveSettings.reduceTransparency
                                             && GraphicsInfo.api !== GraphicsInfo.Software
                                             && GraphicsInfo.api !== GraphicsInfo.Unknown
                                             && source !== null
    readonly property bool ready: active && effectsAvailable
    // Texture providers with the blurred source (Theme.blurTexScale px per point; it is blurred anyway).
    readonly property Item texture: blurred
    readonly property Item secondTexture: secondBlurred
    // Visible Materials using the second blur (each counts itself in and out).
    property int secondUsers: 0

    width: source ? source.width : 0
    height: source ? source.height : 0
    enabled: false

    // Counted in Backdrops.underlayUsers while it captures the underlay.
    readonly property bool _usesUnderlay: ready && source === Backdrops.underlay
    property bool _underlayCounted: false
    function _countUnderlay(on: var): void {
        if (on === _underlayCounted)
            return
        _underlayCounted = on
        Backdrops.underlayUsers += on ? 1 : -1
    }
    on_UsesUnderlayChanged: _countUnderlay(_usesUnderlay)
    Component.onCompleted: _countUnderlay(_usesUnderlay)
    Component.onDestruction: _countUnderlay(false)

    ShaderEffectSource {
        id: capture
        visible: false
        sourceItem: !root.ready ? null : (root.source.backdropSource ? root.source.backdropSource : root.source)
        live: root.live && !root.snapshot
        hideSource: false
        width: root.width
        height: root.height
        textureSize: Theme.blurTexSize(width, height)
        smooth: true
        onSourceItemChanged: if (sourceItem && !live) scheduleUpdate()
        onTextureSizeChanged: if (sourceItem && !live) scheduleUpdate()
    }

    MultiEffect {
        id: blurred
        objectName: "sharedBackdropBlur"
        visible: false
        // The blur runs on a proxy of Theme.blurProxyScale times the size (see Material); the
        // result is a texture that is sampled by coordinates, so it needs no scaling back up.
        width: root.width * Theme.blurProxyScale
        height: root.height * Theme.blurProxyScale
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: root.blur
        blurMax: Theme.blurProxyMax(Theme.blurMax)
        layer.enabled: root.ready
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
    MultiEffect {
        id: secondBlurred
        visible: false
        width: root.width * Theme.blurProxyScale
        height: root.height * Theme.blurProxyScale
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: root.secondBlur
        blurMax: Theme.blurProxyMax(Theme.blurMax)
        layer.enabled: root.ready && root.secondUsers > 0
        layer.smooth: true
        layer.textureSize: capture.textureSize
    }
}
