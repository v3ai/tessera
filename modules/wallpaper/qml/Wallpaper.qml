// STUB — Tessera.Wallpaper / Wallpaper. See ../README.md for the contract.
import QtQuick
import Tessera.Core

Item {
    id: root
    // "home" (behind the home screen) or "lock" (embedded by the lock screen)
    property string variant: "home"
    // 0..1 black veil (driven by the shell for overlays / app launch)
    property real dim: 0
    // 1.0 = normal; >1 zooms (parallax/zoom during unlock & app launch)
    property real zoom: 1.0

    clip: true

    // TODO(wallpaper): real wallpapers (procedural + user images), WallpaperStore,
    // dark-mode variants, blur-on-demand, zoom springs.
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
