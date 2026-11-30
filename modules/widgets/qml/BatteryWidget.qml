// STUB — Tessera.Widgets / BatteryWidget. See ../README.md for the contract.
import QtQuick
import Tessera.Core
import Tessera.Services

WidgetFrame {
    size: "small"
    ShellText {
        anchors.centerIn: parent
        text: Math.round(Battery.level * 100) + "%"
        font: Theme.title1
    }
    // TODO(widgets): ring gauges for phone + Bluetooth devices.
}
