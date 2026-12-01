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
    // Tilt parallax (accelerometer, off under reduceMotion). Thumbnails turn it off.
    property bool parallax: true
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
    readonly property real veilOpacity: Math.min(1, dim + (effectsAvailable ? 0
                                                 : fallbackDim * Math.min(1, blur / overlayBlur)))

    // Local tokens (spec 11.1); see docs/core-requests/wallpaper.md.
    readonly property real overlayBlur: 30      // folder, App Library, search fully shown
    readonly property real maxBlur: 40          // largest radius the effect is set up for
    readonly property real fallbackDim: 0.15    // extra veil instead of blur

    // --- automatic values (home variant) ------------------------------------
    readonly property real searchShown: ShellState.searchOpen ? 1 : Math.max(0, Math.min(1, ShellState.searchProgress))
    // Bool-driven parts spring; finger-driven parts (search pull, unlock drag) follow 1:1.
    property real _overlayDim: ShellState.folderOpen || ShellState.appLibraryOpen ? 0.35 : 0
    Behavior on _overlayDim { SpringBehavior { preset: Motion.smooth } }
    property real _appZoom: ShellState.appVisible ? 0.1 : 0
    Behavior on _appZoom { SpringBehavior { preset: Motion.appLaunch } }
    readonly property real _lockZoom: ShellState.locked ? 0.1 * (1 - Math.max(0, Math.min(1, ShellState.lockProgress))) : 0
    readonly property real autoDim: Math.max(_overlayDim, 0.3 * searchShown)
    property real _overlayBlurNow: ShellState.folderOpen || ShellState.appLibraryOpen ? overlayBlur : 0
    Behavior on _overlayBlurNow { SpringBehavior { preset: Motion.smooth } }
    readonly property real autoBlur: Math.max(_overlayBlurNow, overlayBlur * searchShown)
    readonly property bool _blurOn: effectsAvailable && blur > 0.2
    readonly property real autoZoom: 1 + Math.max(_appZoom, _lockZoom)

    // --- art ------------------------------------------------------------------
    readonly property var entry: WallpaperStore.entry(wallpaperId)
    // Selection change dissolves from the previous art (the overlay below).
    property var _prevEntry: null
    property real _prevFade: 0
    property bool _ready: false
    onEntryChanged: {
        var old = _lastEntry
        _lastEntry = entry
        if (!_ready || !old || !visible || width <= 0)
            return
        _prevEntry = old
        _fadeAnim.stop()
        _prevFade = 1
        _fadeAnim.start()
    }
    property var _lastEntry: null
    NumberAnimation { id: _fadeAnim; target: root; property: "_prevFade"; to: 0
                      duration: 450; easing.type: Easing.InOutQuad }
    // 0 = light palette, 1 = dark; springs so a mode switch is a crossfade.
    property real _mode: dark ? 1 : 0
    Behavior on _mode { SpringBehavior { preset: Motion.smooth } }
    function _mix(i, e) {
        e = e || entry
        var a = e.light[i], b = e.dark[i], t = Math.max(0, Math.min(1, _mode))
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
    }

    // --- parallax -------------------------------------------------------------
    // The art is oversized by `range` on each side so tilting never shows edges.
    readonly property real range: Theme.spacing.m
    readonly property bool parallaxWanted: parallax && !ShellState.reduceMotion && visible
                                           && (variant === "lock" ? ShellState.locked : !ShellState.appVisible && !ShellState.locked)
    onParallaxWantedChanged: _syncParallax()
    Component.onCompleted: { _lastEntry = entry; _ready = true; _syncParallax() }
    Component.onDestruction: _syncParallax(true)
    property bool _holding: false
    function _syncParallax(destroying) {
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
    readonly property real tiltX: -Parallax.x * _tiltGain
    readonly property real tiltY: -Parallax.y * _tiltGain

    clip: true

    WallpaperArt {
        id: art
        x: -root.range + root.tiltX * root.range
        y: -root.range + root.tiltY * root.range
        width: root.width + 2 * root.range
        height: root.height + 2 * root.range
        // Zoom about the screen centre, not the (offset) art centre.
        transformOrigin: Item.Center
        scale: root.zoom
        layer.enabled: root._blurOn
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: root.maxBlur
            blur: Math.min(1, root.blur / root.maxBlur)
            autoPaddingEnabled: false
        }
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
        visible: opacity > 0
        opacity: root._prevFade
        layer.enabled: root._blurOn
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: root.maxBlur
            blur: Math.min(1, root.blur / root.maxBlur)
            autoPaddingEnabled: false
        }
        style: root._prevEntry ? root._prevEntry.style : "mesh"
        seed: root._prevEntry ? root._prevEntry.seed : 0
        c0: root._prevEntry ? root._mix(0, root._prevEntry) : "black"
        c1: root._prevEntry ? root._mix(1, root._prevEntry) : "black"
        c2: root._prevEntry ? root._mix(2, root._prevEntry) : "black"
        c3: root._prevEntry ? root._mix(3, root._prevEntry) : "black"
    }

    // Keep last: the veil (tests and docs address it as the final child).
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.veilOpacity
        visible: opacity > 0
    }
}
