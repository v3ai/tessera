import QtQuick
import Tessera.Kit
import TesseraApp.Weather

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Weather"

    WeatherStore { id: weatherStore }

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { HomeView { store: weatherStore } }
    }
}
