// Material — blurred, tinted, translucent backdrop ("frosted glass").
//
//   Material { kind: "regular"; radius: Theme.radius.tile; anchors.fill: parent }
//
// It captures the part of `source` (default Backdrops.underlay) that lies behind
// it, blurs + saturates it with MultiEffect and lays the kind's tint on top.
// Kinds: ultraThin, thin, regular, thick, chrome, overlay, dock (see Theme.materials).
//
// Rules:
//  * Use ONE Material per panel; draw tiles/rows on top with Theme.fill colours.
//  * Items that live inside the underlay (dock, folders, widgets) must use
//    `source: Backdrops.wallpaper` (capturing your own ancestor is recursive).
//  * Blur Quality (LiveSettings.blurQuality, Theme.blur* tokens): "efficient" (default) captures at
//    0.5 px per point and runs the blur passes themselves at 1 texel per point (the MultiEffect
//    sits on a proxy item Theme.blurProxyScale times the size, drawn scaled up, with blurMax from
//    Theme.blurProxyMax(), so the radius in points is Theme.blurMax = 64 either way). It blurs a
//    snapshot of the underlay, grabbed again whenever the veil shows, its source or rect changes and
//    on Backdrops.invalidateUnderlay() (windows, page, appearance, wallpaper), with no timer: an open
//    veil over a static screen renders no frames. "full" captures at 1 px per point, live.
//  * Software renderer (tests) has no shader effects: we draw `fallback`, an
//    opaque-ish tint, so layouts stay readable.
//  * Accessibility > Reduce Transparency draws the kind's opaque `solid` colour (no blur, nothing
//    shows through); Increase Contrast raises the tint alpha and adds a hairline border.
//  * Children pick their label/fill colours from `vibrant` (dark or light set by `darkStyle`).
//  * Over Backdrops.wallpaper (`shared`) the blur is not done per Material: all Materials with the
//    same blur and saturation share one blurred copy of the wallpaper (Backdrops.acquireBlur) and
//    each one samples its own rect of that texture in its draw call. Moving such a Material
//    (paging, jiggle, folder zoom) and dimming the wallpaper cost no offscreen pass at all.
//  * Panels full of glass that move together (Notification Center, App Library, banners, OSD) set
//    `backdrop` to one MaterialBackdrop: it blurs its source once and every Material whose blur
//    is one of its two amounts samples it in its own draw call, with no offscreen pass at all
//    (`usesBackdrop`). Without a ready backdrop the Material blurs on its own as above.
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property string kind: "regular"
    // A MaterialBackdrop to sample instead of blurring (see the header); `source` follows it.
    property Item backdrop: null
    property Item source: backdrop && backdrop.source ? backdrop.source : Backdrops.underlay
    property real radius: 0
    // Continuous corners (foundations 6.1) for radii of 12 pt and more; false = circular arcs.
    property bool continuous: radius >= 12
    // false: the backdrop is captured (and blurred) once, when the Material becomes visible, and
    // again on refresh(); what moves behind it afterwards is not seen. For a veil that fades in
    // over a scene which only changes because of that fade, a live capture re-blurs every frame.
    property bool live: true
    // > 0: the captured rect moves in steps of this many points, so a Material that only jiggles
    // (rotation or bob of a parent, a fraction of a point) does not re-capture every frame.
    property real snap: 0
    // Overrides (leave undefined to use the kind's values)
    property var tint: undefined
    property real blur: spec.blur
    property real saturation: spec.saturation
    // Extra opacity multiplier for the whole material (e.g. fade in with a gesture)
    property real strength: 1.0
    // For full-screen veils over an opaque backdrop (the underlay, a wallpaper): at full
    // strength nothing below shows through, so an opaque quad goes under the blur and the depth
    // test rejects every pixel of what the veil covers (home screen, wallpaper) instead of
    // drawing it for nothing in each frame the open panel renders. Only with square corners,
    // and only where no ancestor fades (an occluder under a translucent parent would darken).
    property bool occlude: false
    // The blurred backdrop is drawn from a cached texture (see the blur machinery).
    readonly property bool cached: _ownBlur && !shared && radius === 0 && _off.x === 0 && _off.y === 0
                                   && _rect.width === width && _rect.height === height
    readonly property bool occluding: occlude && effectsAvailable && strength >= 1 && radius === 0
                                      && visible && (usesBackdrop || _built)

    readonly property var spec: Theme.materials[kind] !== undefined ? Theme.materials[kind] : Theme.materials.regular
    // Appearance of the material (the "overlay" veil is always dark) and the vibrant colour set for
    // content drawn on it (Theme.vibrant*).
    readonly property bool darkStyle: spec.darkStyle === true
    readonly property var vibrant: Theme.vibrantFor(darkStyle)
    readonly property bool reduceTransparency: LiveSettings.reduceTransparency
    // The colour laid over the blurred backdrop on the GL path (with the Increase Contrast boost).
    readonly property color tintColor: tint !== undefined ? tint : spec.tint
    // What the tint layer draws now: opaque solid with Reduce Transparency, tint with effects,
    // the translucent fallback on the software renderer.
    readonly property color fillColor: reduceTransparency ? spec.solid : (effectsAvailable ? tintColor : (tint !== undefined ? tint : spec.fallback))
    // Accessibility > Reduce Transparency turns the blur off: the opaque solid colour is used.
    readonly property bool effectsAvailable: !LiveSettings.reduceTransparency
                                             && GraphicsInfo.api !== GraphicsInfo.Software
                                             && GraphicsInfo.api !== GraphicsInfo.Unknown
                                             && source !== null
    // Drawn from `backdrop`'s blur (its first or second amount) instead of blurring here.
    readonly property bool _second: backdrop !== null && blur !== backdrop.blur && blur === backdrop.secondBlur
    readonly property bool usesBackdrop: backdrop !== null && backdrop.ready && (blur === backdrop.blur || _second)
    // Blur shared with every other Material over the same (static) wallpaper; see the header.
    // That is Backdrops.wallpaper and any other source that offers a `backdropSource` and a
    // `backdropDim` of its own (the lock screen's wallpaper).
    readonly property bool shared: !usesBackdrop && source !== null
                                   && (source === Backdrops.wallpaper
                                       || (source.backdropDim !== undefined && !!source.backdropSource))
    readonly property bool _ownBlur: effectsAvailable && !usesBackdrop
    // A uniform black veil the source lays over itself (the wallpaper's dim), applied when
    // sampling a shared texture instead of being blurred into it.
    readonly property real _sourceDim: source && source.backdropDim !== undefined ? source.backdropDim : 0
    // The shared blur's output item while `shared` and effects are on.
    property Item _sharedBlur: null
    property var _sharedKey: null
    readonly property real _pad: shared ? 0 : 24
    property rect _rect: Qt.rect(0, 0, width, height)

    opacity: strength

    // Capture rect in source coordinates: our bounds padded by _pad (so the blur
    // has real pixels to pull in), clamped to the source so edges never fade to
    // transparent. _off is where that rect starts relative to us.
    property point _off: Qt.point(-_pad, -_pad)

    // Counted in Backdrops.underlayUsers while this Material itself captures the underlay.
    readonly property bool _usesUnderlay: _ownBlur && !shared && visible && source !== null && source === Backdrops.underlay
    property bool _underlayCounted: false
    function _countUnderlay(on: var): void {
        if (on === _underlayCounted)
            return
        _underlayCounted = on
        Backdrops.underlayUsers += on ? 1 : -1
    }
    on_UsesUnderlayChanged: _countUnderlay(_usesUnderlay)

    // Capture the backdrop again now (only needed with `live: false`).
    // Blur Quality "efficient": a capture of the underlay is a snapshot (see MaterialBackdrop).
    readonly property bool snapshot: Theme.blurSnapshot && source !== null && source === Backdrops.underlay
    function refresh(): void { _grab() }

    // The capture is grabbed once and not drawn again by itself (a snapshot, or live: false):
    // every event that makes the picture stale bumps grabSerial; the capture follows it.
    readonly property bool grabsOnce: _needsGrab()
    // Evaluated on the spot (a change handler may run before the bindings it depends on update).
    function _needsGrab(): bool { return source !== null && ((Theme.blurSnapshot && source === Backdrops.underlay) || !live) }
    property int grabSerial: 0
    function _grab(): void { ++grabSerial }
    function _grabIfShown(): void { if (visible && _needsGrab()) _grab() }
    Connections {
        target: Backdrops
        enabled: root.snapshot && root.visible
        function onUnderlayInvalidated() { root._grab() }
    }
    // A moving or resizing panel re-grabs at most every 100 ms (leading and trailing).
    property bool _rectPending: false
    Timer {
        id: rectGrab
        interval: 100
        onTriggered: if (root._rectPending) { root._rectPending = false; root._grabIfShown(); start() }
    }
    on_RectChanged: {
        if (!visible || !_needsGrab())
            return
        if (rectGrab.running) {
            _rectPending = true
        } else {
            _grab()
            rectGrab.start()
        }
    }

    function updateRect(): var {
        if (!source || !_ownBlur || shared)
            return      // the shared path samples; it captures nothing (see sharedPatch)
        var p = root.mapToItem(source, 0, 0)
        if (snap > 0)
            p = Qt.point(Math.round(p.x / snap) * snap, Math.round(p.y / snap) * snap)
        var x0 = Math.max(0, p.x - _pad), y0 = Math.max(0, p.y - _pad)
        var x1 = Math.min(source.width, p.x + width + _pad), y1 = Math.min(source.height, p.y + height + _pad)
        var r = Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0))
        if (r.x !== _rect.x || r.y !== _rect.y || r.width !== _rect.width || r.height !== _rect.height)
            _rect = r
        var o = Qt.point(x0 - p.x, y0 - p.y)
        if (o.x !== _off.x || o.y !== _off.y)
            _off = o
    }

    // The capture/mask/blur machinery exists only while this Material blurs on its own (or cuts
    // its rect out of the shared blur) and has been visible: a Material that samples a
    // MaterialBackdrop, is hidden, or draws the flat fallback owns none of it. Once built it
    // stays while effects stay on (hiding and showing again, as paging does, must not
    // recreate textures).
    Rectangle {
        objectName: "materialOccluder"
        anchors.fill: parent
        visible: root.occluding
        color: "black"
    }

    property bool _built: false
    on_OwnBlurChanged: _built = _ownBlur && visible
    on_BuiltChanged: _syncShared()
    onVisibleChanged: {
        if (visible && _ownBlur) { _built = true; updateRect() }
        _grabIfShown()
    }
    Loader {
        id: blurLoader
        active: root._ownBlur && root._built && !root.shared
        onLoaded: root.updateRect()
        sourceComponent: Item {
            id: machinery
            Component.onCompleted: capture.scheduleUpdate()
            Connections {
                target: root
                function onGrabSerialChanged() { capture.scheduleUpdate() }
            }
            ShaderEffectSource {
                id: capture
                visible: false
                sourceItem: !root._ownBlur ? null
                            : root.visible ? root.source : null
                sourceRect: root._rect
                live: root.live && !root.snapshot
                hideSource: false
                // A texture that is not live is only drawn again on scheduleUpdate(): grab when
                // the source is (re)set, or the area or resolution changes while it shows.
                onSourceItemChanged: if (sourceItem && !live) scheduleUpdate()
                onTextureSizeChanged: if (sourceItem && !live) scheduleUpdate()
                width: root._rect.width
                height: root._rect.height
                // Blurred anyway: capture at Theme.blurTexScale px per logical point (0.5 efficient, 1 full).
                textureSize: Theme.blurTexSize(width, height)
                smooth: true
            }

            Item {
                id: mask
                visible: false
                layer.enabled: root._ownBlur
                width: capture.width
                height: capture.height
                Rectangle {
                    visible: !root.continuous
                    x: -root._off.x
                    y: -root._off.y
                    width: root.width
                    height: root.height
                    radius: root.radius
                    color: "black"
                }
                ContinuousRect {
                    visible: root.continuous
                    x: -root._off.x
                    y: -root._off.y
                    width: root.width
                    height: root.height
                    radius: root.radius
                    color: "black"
                }
            }

            // The blur levels are sized from the item's size in points, so the effect runs on a
            // proxy item Theme.blurProxyScale (k) times the size, drawn scaled back up, with
            // blurMax scaled by k: the same radius in points, with k^2 the pixels per pass.
            MultiEffect {
                x: root._off.x
                y: root._off.y
                width: capture.width * Theme.blurProxyScale
                height: capture.height * Theme.blurProxyScale
                scale: 1 / Theme.blurProxyScale
                transformOrigin: Item.TopLeft
                visible: root._ownBlur
                source: capture
                autoPaddingEnabled: false
                blurEnabled: true
                blur: root.blur
                blurMax: Theme.blurProxyMax(Theme.blurMax)
                saturation: root.saturation
                maskEnabled: true
                maskSource: mask
                // A veil that covers its whole source (Control Center, the switcher, the power
                // sheet) is cached: the blur's last pass mixes six blur levels per pixel, and
                // without the cache it ran at full resolution in every frame the veil was on
                // screen. Cached, a frame draws one texture and the blur runs only when the
                // backdrop or the amount changes. Not for shaped or partial Materials: their
                // mask edge would be drawn at the cache's resolution (Theme.blurTexScale px per point).
                layer.enabled: root.cached
                layer.smooth: true
                layer.textureSize: capture.textureSize
            }
        }
    }

    // Sampling a shared texture at our position, with our shape: `backdrop`'s blur (with our
    // saturation), or the shared blur of the wallpaper (blurred and saturated already).
    Loader {
        anchors.fill: parent
        active: root.usesBackdrop || (root.shared && root._ownBlur && root._built && root._sharedBlur !== null)
        sourceComponent: Item {
            id: patch

            // Where this item lies in the backdrop (0..1), refreshed every animation frame while
            // visible, like the capture rect above.
            property rect area: Qt.rect(0, 0, 1, 1)
            function updateArea(): void {
                const s = root.usesBackdrop ? root.backdrop.source : root.source
                if (!s || s.width <= 0 || s.height <= 0)
                    return
                const p0 = patch.mapToItem(s, 0, 0)
                const p1 = patch.mapToItem(s, patch.width, patch.height)
                const r = Qt.rect(p0.x / s.width, p0.y / s.height, (p1.x - p0.x) / s.width, (p1.y - p0.y) / s.height)
                if (r.x !== area.x || r.y !== area.y || r.width !== area.width || r.height !== area.height)
                    area = r
            }
            Connections {
                target: patch.Window.window
                enabled: patch.visible
                function onAfterAnimating() { patch.updateArea() }
            }
            onWidthChanged: updateArea()
            onHeightChanged: updateArea()
            Component.onCompleted: updateArea()

            // Visible users of the second blur keep that texture alive.
            readonly property bool usesSecond: root.usesBackdrop && root._second && visible
            property bool _counted: false
            function countSecond(on: var): void {
                if (on === _counted || !root.backdrop)
                    return
                _counted = on
                root.backdrop.secondUsers += on ? 1 : -1
            }
            onUsesSecondChanged: countSecond(usesSecond)
            Component.onDestruction: countSecond(false)

            // The shape mask, drawn once per size change.
            Item {
                id: patchMask
                visible: false
                width: patch.width
                height: patch.height
                layer.enabled: true
                Rectangle {
                    visible: !root.continuous
                    anchors.fill: parent
                    radius: root.radius
                    color: "black"
                }
                ContinuousRect {
                    visible: root.continuous
                    anchors.fill: parent
                    radius: root.radius
                    color: "black"
                }
            }

            ShaderEffect {
                objectName: root.usesBackdrop ? "backdropPatch" : "sharedPatch"
                anchors.fill: parent
                property var source: !root.usesBackdrop ? root._sharedBlur
                                     : root._second ? (patch._counted ? root.backdrop.secondTexture : null)
                                                    : root.backdrop.texture
                property var maskSource: patchMask
                property rect area: patch.area
                property real saturation: root.usesBackdrop ? root.saturation : 0
                property real dim: root._sourceDim
                fragmentShader: Qt.resolvedUrl("shaders/materialpatch.frag.qsb")
            }
        }
    }

    // The tint layer: a plain Rectangle for small radii, continuous corners from 12 pt (6.1).
    Rectangle {
        id: tintLayer
        objectName: !root.continuous ? "materialTint" : ""
        visible: !root.continuous
        anchors.fill: parent
        radius: root.radius
        color: root.fillColor
        // Increase Contrast: one hairline inner border.
        border.width: Theme.increaseContrast ? Theme.hairline : 0
        border.color: Theme.materialBorder(root.darkStyle)
    }
    ContinuousRect {
        objectName: root.continuous ? "materialTint" : ""
        visible: root.continuous
        anchors.fill: parent
        radius: root.radius
        color: root.fillColor
        border.width: Theme.increaseContrast ? Theme.hairline : 0
        border.color: Theme.materialBorder(root.darkStyle)
    }

    Connections {
        target: root.Window.window
        enabled: root._ownBlur && !root.shared && root.visible
        function onAfterAnimating() { root.updateRect() }
    }
    onWidthChanged: updateRect()
    onHeightChanged: updateRect()
    onSourceChanged: { _syncShared(); updateRect(); _grabIfShown() }
    onSharedChanged: { _syncShared(); updateRect() }
    onEffectsAvailableChanged: { _syncShared(); updateRect() }
    onUsesBackdropChanged: updateRect()
    Connections {
        target: Theme
        function onBlurSnapshotChanged() { root._grabIfShown() }
    }
    onBlurChanged: _syncShared()
    onSaturationChanged: _syncShared()
    Component.onCompleted: { _completed = true; if (visible && _ownBlur) _built = true; _syncShared(); updateRect(); _countUnderlay(_usesUnderlay) }
    Component.onDestruction: { _countUnderlay(false); _releaseShared() }

    property bool _completed: false
    function _syncShared(): void {
        if (!_completed)
            return
        const want = shared && effectsAvailable && _built
        const k = want ? [source, blur, saturation, Theme.blurMax] : null
        const old = _sharedKey
        if (k && old && k[0] === old[0] && k[1] === old[1] && k[2] === old[2] && k[3] === old[3] && _sharedBlur)
            return
        _releaseShared()
        if (!k)
            return
        _sharedKey = k
        _sharedBlur = Backdrops.acquireBlur(source, blur, saturation, Theme.blurMax)
    }
    function _releaseShared(): void {
        if (_sharedBlur)
            Backdrops.releaseBlur(_sharedBlur)
        _sharedBlur = null
        _sharedKey = null
    }
}
