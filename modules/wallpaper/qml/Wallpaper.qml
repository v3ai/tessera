// Tessera.Wallpaper / Wallpaper. See ../README.md for the contract.
//
// The home wallpaper computes its own dim and zoom from ShellState; no other
// module writes them (they write their ShellState properties and the wallpaper
// reacts). `dim`/`zoom` stay assignable so tests can override them (assigning
// breaks the automatic binding).
//
// Art: procedural shader wallpapers chosen through WallpaperStore (home and
// lock separately), light/dark palettes crossfaded on ShellState.darkMode.
// Zoom, dim and the tilt parallax are pure GPU transforms of a cached layer.
import QtQuick
import QtQuick.Effects
import Tessera.Core

Item {
    id: root
    // "home" (behind the home screen) or "lock" (embedded by the lock screen)
    property string variant: "home"
    // Which wallpaper to show. Follows WallpaperStore for this variant; assign
    // to preview a specific one (picker thumbnails, screenshots).
    property string wallpaperId: variant === "lock" ? WallpaperStore.lockId : WallpaperStore.homeId
    // Appearance; follows the system setting.
    property bool dark: ShellState.darkMode
    // Tilt parallax (accelerometer, off under reduceMotion). Thumbnails turn it off. Follows the
    // display.parallax setting (a performance-tier default) and needs an accelerometer.
    property bool parallax: LiveSettings.parallax && DeviceCapabilities.hasAccelerometer
    // 0..1 black veil. Home: max(folder/app library 0.35, search 0.3 * shown).
    property real dim: variant === "home" ? autoDim : 0
    // 1.0 = rest; >1 zooms. Home: +0.1 while an app is in front, and from +0.1
    // down to 1.0 as the lock screen is swiped away.
    property real zoom: variant === "home" ? autoZoom : 1.0
    // Blur radius in points (0 = sharp). Home: max(folder/app library 30, search 30 * shown).
    // A GPU blur of the cached art layer; without effects (software renderer, reduce
    // transparency) it becomes extra dim instead (`fallbackDim` at full blur).
    property real blur: variant === "home" ? autoBlur : 0
    // GPU effects usable; assignable so tests can check both paths.
    property bool effectsAvailable: GraphicsInfo.api !== GraphicsInfo.Software
                                    && GraphicsInfo.api !== GraphicsInfo.Unknown
                                    && !LiveSettings.reduceTransparency
    // What the veil shows: `dim`, plus the blur fallback when there is no GPU blur.
    // A plain colour has nothing to blur (the blur of a solid colour is that colour): no blur copy
    // is made and the no-GPU fallback adds no extra dim. Light plain colours get a faint veil
    // (`legibilityVeil`) so the white shell text stays readable.
    readonly property bool solid: entry.style === "solid"
    readonly property real veilOpacity: Math.min(1, dim + legibilityVeil
                                                 + (effectsAvailable || solid ? 0
                                                    : fallbackDim * Math.min(1, blur / overlayBlur)))
    // Mean luminance (0..1) of the art as shown, in the current appearance, veil included. The shell's
    // status bar samples the rendered pixels; this is the same number without a readback, and
    // `lightArt` is the status bar's rule: dark content above 0.62.
    readonly property real artLuminance: {
        var l = 0
        for (var i = 0; i < 4; ++i) {
            var c = _mix(i)
            l += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        }
        return l / 4 * (1 - veilOpacity)
    }
    readonly property bool lightArt: artLuminance > 0.62

    // Local tokens (spec 11.1); see docs/core-requests/wallpaper.md.
    readonly property real overlayBlur: 30      // folder, App Library, search fully shown
    readonly property real maxBlur: 40          // largest radius the effect is set up for
    readonly property real fallbackDim: 0.15    // extra veil instead of blur
    // Veil over light plain colours: 0 up to luminance 0.6, 0.55 per luminance above it (white: 0.22).
    readonly property real legibilityVeil: solid ? Math.max(0, _plainLuminance - 0.6) * 0.55 : 0
    readonly property real _plainLuminance: {
        var c = _mix(0)
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    }

    // --- automatic values (home variant) ------------------------------------
    readonly property real searchShown: ShellState.searchOpen ? 1 : Math.max(0, Math.min(1, ShellState.searchProgress))
    // Bool-driven parts spring; finger-driven parts (search pull, unlock drag, the App Library as the
    // pager shows it) follow 1:1. Without a home screen reporting the library's share
    // (ShellState.appLibraryShown < 0), appLibraryOpen springs it in like a folder.
    readonly property real _libraryShown: Math.max(0, Math.min(1, ShellState.appLibraryShown))
    readonly property bool _libraryByBool: ShellState.appLibraryShown < 0 && ShellState.appLibraryOpen
    property real _overlayDim: ShellState.folderOpen || _libraryByBool ? 0.35 : 0
    Behavior on _overlayDim { SpringBehavior { preset: Motion.smooth } }
    property real _appZoom: ShellState.appVisible ? 0.1 : 0
    Behavior on _appZoom { SpringBehavior { preset: Motion.appLaunch } }
    readonly property real _lockZoom: ShellState.locked ? 0.1 * (1 - Math.max(0, Math.min(1, ShellState.lockProgress))) : 0
    readonly property real autoDim: Math.max(_overlayDim, 0.35 * _libraryShown, 0.3 * searchShown)
    property real _overlayBlurNow: ShellState.folderOpen || _libraryByBool ? overlayBlur : 0
    Behavior on _overlayBlurNow { SpringBehavior { preset: Motion.smooth } }
    readonly property real autoBlur: Math.max(_overlayBlurNow, overlayBlur * _libraryShown, overlayBlur * searchShown)
    readonly property bool _blurOn: effectsAvailable && blur > 0.2 && !solid
    // 0 sharp .. 1 fully blurred (the blur radius is fixed at overlayBlur; larger values clamp).
    readonly property real _blurFrac: _blurOn ? Math.min(1, blur / overlayBlur) : 0
    // Texture scale of the blurred copies, relative to physical pixels: half resolution (Full), or
    // 0.5 pixel per logical point (Blur Quality "efficient"; at 2.75x that is 0.18 of the physical
    // pixels). The blur strength (blurMax) does not depend on the texture size.
    readonly property real _blurK: Theme.blurEfficient ? 0.5 / _dpr : 0.5
    function _texSize(w: var, h: var, k: var): var {
        return Qt.size(Math.max(1, Math.ceil(w * _dpr * k)), Math.max(1, Math.ceil(h * _dpr * k)))
    }
    readonly property real autoZoom: 1 + Math.max(_appZoom, _lockZoom)

    // --- art ------------------------------------------------------------------
    readonly property var entry: WallpaperStore.entry(wallpaperId)
    // Selection change dissolves from the previous art (the overlay below).
    property var _prevEntry: null
    readonly property real _prevFade: Math.max(0, Math.min(1, _fade.value))
    property bool _ready: false
    onEntryChanged: {
        var old = _lastEntry
        _lastEntry = entry
        if (!_ready || !old || !visible || width <= 0)
            return
        _prevEntry = old
        _fade.snapTo(1)
        _fade.animateTo(0)
    }
    property var _lastEntry: null
    SpringValue { id: _fade; preset: Motion.fade }
    // 0 = light palette, 1 = dark; springs so a mode switch is a crossfade.
    property real _mode: dark ? 1 : 0
    Behavior on _mode { SpringBehavior { preset: Motion.smooth } }
    function _mix(i: var, e: var): var {
        e = e || entry
        var a = e.light[i], b = e.dark[i], t = Math.max(0, Math.min(1, _mode))
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
    }

    // --- parallax -------------------------------------------------------------
    // The art is oversized by `range` on each side so tilting never shows edges.
    readonly property real range: Theme.spacing.m
    readonly property bool parallaxWanted: parallax && !ShellState.reduceMotion && ShellState.screenOn && visible
                                           && (variant === "lock" ? ShellState.locked : !ShellState.appVisible && !ShellState.locked)
    onParallaxWantedChanged: _syncParallax()
    Component.onCompleted: { _lastEntry = entry; _ready = true; _syncParallax() }
    Component.onDestruction: _syncParallax(true)
    property bool _holding: false
    function _syncParallax(destroying: var): void {
        var want = parallaxWanted && !destroying
        if (want === _holding)
            return
        _holding = want
        if (want)
            Parallax.retain()
        else
            Parallax.release()
    }
    // The tilt gain springs to 0 when parallax stops being wanted (app launch,
    // lock, reduceMotion) so the art glides back instead of snapping.
    property real _tiltGain: parallaxWanted ? 1 : 0
    Behavior on _tiltGain { SpringBehavior { preset: Motion.smooth } }
    // The tilt target is a whole physical pixel, so a phone at rest shows the art on the pixel grid.
    // Parallax publishes in ~1 px steps at most every 50 ms; the art does not jump between them but
    // follows through a spring that runs on the animation driver only while it is moving (no frames
    // at rest, and sensor noise below Parallax's dead band never retargets it). Moving the art is a
    // transform of its cached layer: the shader, the blurred copy and the shared Material blurs
    // (which capture the art at rest) are not re-rendered by tilt.
    readonly property real _dpr: Math.max(1, Screen.devicePixelRatio)
    function _snap(v: var): real { return Math.round(v * range * _dpr) / (range * _dpr) }
    readonly property real tiltTargetX: _snap(-Parallax.x * _tiltGain)
    readonly property real tiltTargetY: _snap(-Parallax.y * _tiltGain)
    // Local tokens: a short critically damped follow (core has no preset this quick and non-bouncy).
    readonly property var _tiltPreset: ({ response: 0.2, dampingFraction: 1.0 })
    readonly property real _tiltEpsilon: 0.002    // tilt units (1 = range points): about 0.1 physical pixel
    readonly property real tiltX: _tiltSpringX.value
    readonly property real tiltY: _tiltSpringY.value
    // True while the art is gliding between pixel targets (tests and measurements).
    readonly property bool tiltMoving: _tiltSpringX.running || _tiltSpringY.running
    onTiltTargetXChanged: _tiltSpringX.animateTo(tiltTargetX)
    onTiltTargetYChanged: _tiltSpringY.animateTo(tiltTargetY)
    SpringValue { id: _tiltSpringX; preset: root._tiltPreset; epsilon: root._tiltEpsilon }
    SpringValue { id: _tiltSpringY; preset: root._tiltPreset; epsilon: root._tiltEpsilon }

    clip: true

    // The sharp art. Zoom and tilt are transforms of it; the blur below is NOT a layer effect
    // of it (that re-ran a full-resolution blur on every frame of a blur ramp, zoom and tilt).
    WallpaperArt {
        id: art
        x: -root.range + root.tiltX * root.range
        y: -root.range + root.tiltY * root.range
        width: root.width + 2 * root.range
        height: root.height + 2 * root.range
        // Zoom about the screen centre, not the (offset) art centre.
        transformOrigin: Item.Center
        scale: root.zoom
        // Stays visible when fully blurred: an invisible item is not captured by the effect
        // sources below (it is just one more cached half-resolution texture quad).
        style: root.entry.style
        seed: root.entry.seed
        c0: root._mix(0)
        c1: root._mix(1)
        c2: root._mix(2)
        c3: root._mix(3)
    }

    // Previous art, fading out over the new one after a selection change.
    WallpaperArt {
        x: art.x; y: art.y; width: art.width; height: art.height
        transformOrigin: Item.Center
        scale: root.zoom
        visible: opacity > 0 && root._blurFrac <= 0
        opacity: root._prevFade
        style: root._prevEntry ? root._prevEntry.style : "mesh"
        seed: root._prevEntry ? root._prevEntry.seed : 0
        c0: root._prevEntry ? root._mix(0, root._prevEntry) : "black"
        c1: root._prevEntry ? root._mix(1, root._prevEntry) : "black"
        c2: root._prevEntry ? root._mix(2, root._prevEntry) : "black"
        c3: root._prevEntry ? root._mix(3, root._prevEntry) : "black"
    }

    // The blurred art, made once per art change at reduced resolution (a layer: it renders
    // again only when the art's colours change, never for zoom, tilt or the blur amount).
    // The blur amount is the opacity of this copy over the sharp art.
    // Kept resident while effects are on, so the first frame of a blur ramp only fades it in
    // instead of rendering it. At rest it is clipped to one point: its layer stays alive, but
    // it is not one more full-screen blended quad in every frame of the home screen.
    Item {
        id: blurredClip
        objectName: "wallpaperBlurredClip"
        clip: true
        width: root._blurFrac > 0 ? root.width : 1
        height: root._blurFrac > 0 ? root.height : 1
    MultiEffect {
        id: blurredArt
        objectName: "wallpaperBlurred"
        x: art.x; y: art.y; width: art.width; height: art.height
        transformOrigin: Item.Center
        scale: root.zoom
        visible: root.effectsAvailable && !root.solid && (root._blurFrac > 0 || Backdrops.wallpaper === root)
        opacity: Math.max(root._blurFrac, 0.004)
        source: ShaderEffectSource {
            sourceItem: art
            visible: false
            live: true
            textureSize: root._texSize(art.width, art.height, root._blurK)
            smooth: true
        }
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: root.maxBlur * 0.5     // strength does not depend on the texture size
        blur: root.overlayBlur / root.maxBlur
        layer.enabled: visible
        layer.smooth: true
        layer.textureSize: root._texSize(art.width, art.height, root._blurK)
    }
    }

    // What the shared blurs of Materials (Backdrops) capture instead of this item: the art as it
    // sits at rest (no zoom, no tilt, not blurred, not dimmed), in this item's own coordinates.
    // Zoom, tilt, the blur ramp and the dim therefore never re-run those blurs; Materials apply
    // `backdropDim` themselves when they sample the blurred copy.
    readonly property Item backdropSource: backdropPlain
    readonly property real backdropDim: veilOpacity
    Item {
        id: backdropPlain
        objectName: "wallpaperBackdropSource"
        visible: false      // only ever captured (Backdrops)
        width: root.width
        height: root.height
        ShaderEffectSource {
            anchors.fill: parent
            // Only ever rendered while a shared blur captures this item.
            sourceItem: art
            sourceRect: Qt.rect(root.range, root.range, root.width, root.height)
            live: true
            textureSize: root._texSize(root.width, root.height, root._blurK)
            smooth: true
        }
    }

    // Keep last: the veil (tests and docs address it as the final child).
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.veilOpacity
        visible: opacity > 0
    }
}
