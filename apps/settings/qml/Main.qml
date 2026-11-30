import QtQuick
import Tessera.Kit

// Root of Settings. tessera-settings://<panel> links arrive through DeepLink (see RootPage.open).
AppWindow {
    title: "Settings"

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { RootPage { } }
    }
}
