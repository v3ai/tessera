// STUB — Tessera.Widgets / ClockWidget. See ../README.md for the contract.
import QtQuick
import Tessera.Core

WidgetFrame {
    id: root
    size: "small"
    Column {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        spacing: 2
        ShellText { text: Clock.shortDate; font: Theme.footnote; color: Theme.secondaryLabel }
        ShellText { objectName: "widgetTime"; text: Clock.time; font: Theme.title1 }
    }
    // TODO(widgets): analog face, world clocks, alarms.
}
