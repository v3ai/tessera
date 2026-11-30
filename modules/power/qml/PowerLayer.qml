// STUB — Tessera.Power / PowerLayer. See ../README.md for the contract.
// Minimal: power key short press locks, long press opens the power sheet.
import QtQuick
import Tessera.Core

Item {
    id: root

    Connections {
        target: HardwareKeys
        function onPowerShortPress() {
            if (!ShellState.locked)
                ShellState.lock()
        }
        function onPowerLongPress() {
            Haptics.impact(Haptics.Heavy)
            ShellState.powerMenuOpen = true
        }
    }

    Item {
        anchors.fill: parent
        visible: ShellState.powerMenuOpen
        Rectangle { anchors.fill: parent; color: Theme.dimmer }
        TapHandler { onTapped: ShellState.powerMenuOpen = false }
        Placeholder {
            objectName: "powerSheet"
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.margin
            height: 140
            title: "Slide to power off"
            note: "TODO(power): slider, emergency call, cancel; low-battery alerts; screen blanking"
        }
    }
}
