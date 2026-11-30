import QtQuick
import QtTest
import Tessera.Core
import Tessera.Power

Item {
    width: 393
    height: 851

    PowerLayer { id: power; anchors.fill: parent }

    TestCase {
        name: "Power"
        when: windowShown

        function init() {
            ShellState.reset()
            HardwareKeys.longPressMs = 50
        }
        function cleanup() { HardwareKeys.longPressMs = 600 }

        function test_shortPressLocks() {
            verify(!ShellState.locked)
            HardwareKeys.click("power")
            verify(ShellState.locked)
        }
        function test_longPressOpensSheet() {
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.locked)
            verify(findChild(power, "powerSheet").visible)
        }
    }
}
