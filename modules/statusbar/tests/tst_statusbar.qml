import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.StatusBar

Item {
    width: 393
    height: 851

    StatusBar { id: bar; anchors.fill: parent }

    TestCase {
        name: "StatusBar"
        when: windowShown

        function init() { ShellState.reset() }

        function test_clockAndBattery() {
            compare(findChild(bar, "clock").text, Clock.time)
            Battery.level = 0.42
            compare(findChild(bar, "batteryPercent").text, "42%")
            Battery.level = 0.82
        }
        function test_hiddenUnderControlCenter() {
            var b = findChild(bar, "statusBar")
            verify(b.visible)
            compare(b.height, Theme.statusBarHeight)
            ShellState.ccOpen = true
            verify(!b.visible)
        }
    }
}
