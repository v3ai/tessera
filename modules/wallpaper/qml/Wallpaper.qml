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

    // --- automatic values (home variant) ------------------------------------
    readonly property real searchShown: ShellState.searchOpen ? 1 : Math.max(0, Math.min(1, ShellState.searchProgress))
    // Bool-driven parts spring; finger-driven parts (search pull, unlock drag) follow 1:1.
    property real _overlayDim: ShellState.folderOpen || ShellState.appLibraryOpen ? 0.35 : 0
    Behavior on _overlayDim { SpringBehavior { preset: Motion.smooth } }
    property real _appZoom: ShellState.appVisible ? 0.1 : 0
    Behavior on _appZoom { SpringBehavior { preset: Motion.appLaunch } }
    readonly property real _lockZoom: ShellState.locked ? 0.1 * (1 - Math.max(0, Math.min(1, ShellState.lockProgress))) : 0
    readonly property real autoDim: Math.max(_overlayDim, 0.3 * searchShown)
    readonly property real autoZoom: 1 + Math.max(_appZoom, _lockZoom)

    // --- art ------------------------------------------------------------------
    readonly property var entry: WallpaperStore.entry(wallpaperId)
    // 0 = light palette, 1 = dark; springs so a mode switch is a crossfade.
    property real _mode: dark ? 1 : 0
    Behavior on _mode { SpringBehavior { preset: Motion.smooth } }
    function _mix(i) {
        var a = entry.light[i], b = entry.dark[i], t = Math.max(0, Math.min(1, _mode))
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
    }

    // --- parallax -------------------------------------------------------------
    // The art is oversized by `range` on each side so tilting never shows edges.
    readonly property real range: Theme.spacing.m
    readonly property bool parallaxWanted: parallax && !ShellState.reduceMotion && visible
                                           && (variant === "lock" ? ShellState.locked : !ShellState.appVisible && !ShellState.locked)
    onParallaxWantedChanged: _syncParallax()
    Component.onCompleted: _syncParallax()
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
    readonly property real tiltX: parallaxWanted ? -Parallax.x : 0
    readonly property real tiltY: parallaxWanted ? -Parallax.y : 0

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
        style: root.entry.style
        seed: root.entry.seed
        c0: root._mix(0)
        c1: root._mix(1)
        c2: root._mix(2)
        c3: root._mix(3)
    }

    // Keep last: the veil (tests and docs address it as the final child).
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.dim
        visible: opacity > 0
    }
}
