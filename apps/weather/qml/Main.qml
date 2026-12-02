import QtQuick
import Tessera.Kit
import TesseraApp.Weather

// Root of the app: always a Kit AppWindow. The compositor sizes it (edge to edge, see AppWindow).
AppWindow {
    title: "Weather"
    // White text over the sky in every condition: light status bar content too. The empty state
    // and the places list are plain Kit pages (automatic).
    statusBarStyle: nav.depth === 1 && weatherStore.locations.length > 0 ? "light" : "auto"

    WeatherStore { id: weatherStore }

    NavigationStack {
        id: nav
        objectName: "nav"
        anchors.fill: parent
        initialItem: Component { HomeView { store: weatherStore } }
    }
}
