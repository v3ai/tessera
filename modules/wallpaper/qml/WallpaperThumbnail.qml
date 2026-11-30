// Picker thumbnail: a static preview of one wallpaper in the chosen appearance.
// Square-cornered; wrap it in a clipped rounded item if the picker needs corners.
//   WallpaperThumbnail { wallpaperId: model.id; width: 96; height: 208 }
import QtQuick
import Tessera.Core

Item {
    id: root
    property string wallpaperId: WallpaperStore.defaultId
    property bool dark: ShellState.darkMode

    Wallpaper {
        anchors.fill: parent
        variant: "home"
        wallpaperId: root.wallpaperId
        dark: root.dark
        parallax: false
        dim: 0
        zoom: 1
    }
}
