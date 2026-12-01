import QtQuick
import Tessera.Kit

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Notes"

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { FoldersPage { } }
    }
}
