// HomeInk - colours for text and marks drawn directly on the home wallpaper (icon labels, page
// dots, the search pill). White on dark art, dark on light art, so a white or pastel plain
// wallpaper stays readable. `light` is the wallpaper's own known luminance
// (`Backdrops.wallpaper.lightArt`, no pixel sampling): it changes only when the wallpaper, the
// appearance or the wallpaper's dim does. Local until core has an adaptive `Theme.onWallpaper`
// (docs/core-requests/homescreen.md).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    readonly property bool light: Backdrops.wallpaper !== null && Backdrops.wallpaper.lightArt === true

    readonly property color primary: light ? Qt.rgba(0.11, 0.11, 0.12, 0.92) : Theme.onWallpaper
    readonly property color secondary: light ? Qt.rgba(0.11, 0.11, 0.12, 0.62) : Theme.onWallpaperSecondary
    // The 1 pt legibility drop under labels: dark on dark art, a light one on light art.
    readonly property color shadow: light ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(0, 0, 0, 0.3)
}
