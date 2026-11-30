// Backdrops — the items Materials blur. OWNED BY CORE; set by shell/Main.qml
// (and by tessera-shot when rendering a single component).
//   underlay:  wallpaper + home screen + app windows (everything below the
//              system overlays). Default source for Material.
//   wallpaper: the home wallpaper only. Use for materials that live *inside*
//              the underlay (dock, folders, widgets) to avoid recursive capture.
pragma Singleton
import QtQuick

QtObject {
    property Item underlay: null
    property Item wallpaper: null
}
