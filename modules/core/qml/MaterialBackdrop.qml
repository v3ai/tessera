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
    function refresh() { capture.scheduleUpdate() }
    // Blur Quality "efficient": the underlay is captured when this becomes active, on
    // Backdrops.invalidateUnderlay() and every Theme.blurSnapshotInterval, not on every change.
    readonly property bool snapshot: Theme.blurSnapshot && source === Backdrops.underlay
    Timer {
        objectName: "backdropSnapshotTimer"
        interval: Theme.blurSnapshotInterval
        repeat: true
        running: root.ready && root.live && root.snapshot && root.visible
        onTriggered: capture.scheduleUpdate()
    }
    Connections {
        target: Backdrops
        enabled: root.ready && root.snapshot
        function onUnderlayInvalidated() { capture.scheduleUpdate() }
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
    function _countUnderlay(on) {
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
