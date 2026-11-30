import QtQuick
import Tessera.Kit

// Root of the app: the browser fills the window; the compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Browser"

    BrowserRoot {
        anchors.fill: parent
    }
}
