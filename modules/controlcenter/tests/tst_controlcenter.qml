import QtQuick
import QtTest
import Tessera.Core
import Tessera.ControlCenter

Item {
    id: root
    width: 393
    height: 851

    ControlCenter { id: cc; anchors.fill: parent }

    TestCase {
        name: "ControlCenter"
        when: windowShown

        function init() { ShellState.reset() }

        function test_pullDownFromTopRightOpens() {
            mousePress(root, 340, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 340, 10 + i * 20)
                wait(5)
            }
            verify(ShellState.ccProgress > 0.5)
            compare(ShellState.activeGesture, "controlcenter")
            mouseRelease(root, 340, 210)
            verify(ShellState.ccOpen)
            compare(ShellState.activeGesture, "")
        }
        function test_pullFromTopLeftIgnored() {
            mousePress(root, 40, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 40, 10 + i * 20)
                wait(5)
            }
            mouseRelease(root, 40, 210)
            verify(!ShellState.ccOpen)
        }
        function test_tapClosesWhenOpen() {
            ShellState.ccOpen = true
            mouseClick(root, 196, 800)
            verify(!ShellState.ccOpen)
        }
    }
}
