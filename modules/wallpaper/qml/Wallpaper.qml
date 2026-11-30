// STUB — Tessera.Wallpaper / Wallpaper. See ../README.md for the contract.
//
// The home wallpaper computes its own dim and zoom from ShellState; no other
// module writes them (they write their ShellState properties and the wallpaper
// reacts). `dim`/`zoom` stay assignable so tests can override them (assigning
// breaks the automatic binding).
import QtQuick
import Tessera.Core

Item {
    id: root
    // "home" (behind the home screen) or "lock" (embedded by the lock screen)
    property string variant: "home"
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

    clip: true

    // TODO(wallpaper): real wallpapers (procedural + user images), WallpaperStore,
    // dark-mode variants, blur-on-demand, parallax.
    Rectangle {
        anchors.fill: parent
        scale: root.zoom
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.variant === "lock" ? "#1B2A6B" : "#20307A" }
            GradientStop { position: 0.55; color: "#6A3FA0" }
            GradientStop { position: 1.0; color: "#E0785A" }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.dim
        visible: opacity > 0
    }
}
