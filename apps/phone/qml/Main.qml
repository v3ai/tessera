import QtQuick
import Tessera.Kit

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Phone"
    // The call screen is dark in both schemes: light status bar content while it shows.
    statusBarStyle: phoneRoot.callShown ? "light" : "auto"

    PhoneRoot {
        id: phoneRoot
        anchors.fill: parent
    }
}
