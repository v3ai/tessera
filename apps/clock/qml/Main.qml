import QtQuick
import Tessera.Kit

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Clock"

    ClockContent {
        anchors.fill: parent
    }
}
