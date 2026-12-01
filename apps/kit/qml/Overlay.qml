// Overlay - base of Sheet, ActionSheet, Alert and ContextMenu.
//
// Declare an overlay anywhere (typically inside the Page that uses it):
//
//   Page { ...
//       ActionSheet { id: confirm; anchors.fill: parent; actions: [...] }
//       ListRow { onClicked: confirm.present() } }
//
// When presented inside an AppWindow it moves itself into the window's overlay layer
// (`AppWindow.overlay`, above every page and the nav bar) and fills it, like a QtQuick
// Controls Popup. Its QObject parent is unchanged, so it is destroyed with the page that
// declared it and ids of the declaring file stay visible. Outside an AppWindow (tests that
// host it in a plain Item) it simply stays where it was declared. Set `hosted: false` to opt out.
import QtQuick
import QtQuick.Window

Item {
    id: base
    property bool hosted: true
    // Overlays float above the base level: lists and cards inside them draw the elevated
    // (lighter in dark) backgrounds (foundations spec 4.6).
    Elevation.elevated: true
    // The item the overlay should blur / cover (the window's content layer), or null.
    readonly property Item windowContent: Window.window && Window.window.contentRoot ? Window.window.contentRoot : null

    function _attach() {
        if (!hosted)
            return
        const w = Window.window
        const host = w && w.overlay ? w.overlay : null
        if (host && base.parent !== host) {
            base.parent = host
            base.anchors.fill = host
        }
    }
}
