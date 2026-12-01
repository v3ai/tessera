import QtQuick
import Tessera.Kit

// Root of the app: always a Kit AppWindow. The compositor sizes it (393 x 807 pt).
AppWindow {
    title: "Calculator"

    CalculatorView {
        objectName: "calculator"
        freshStart: KitSettings.mock
        anchors.fill: parent
    }
}
