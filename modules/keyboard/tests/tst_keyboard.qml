import QtQuick
import QtTest
import Tessera.Core
import Tessera.Keyboard

Item {
    width: 393
    height: 851

    Keyboard { id: keyboard; anchors.fill: parent }

    TestCase {
        name: "Keyboard"
        when: windowShown

        function init() { ShellState.reset() }

        function test_hiddenUntilNeeded() {
            var panel = findChild(keyboard, "inputPanel")
            verify(panel)
            verify(!panel.active)
            compare(ShellState.keyboardVisible, false)
            compare(ShellState.keyboardHeight, 0)
        }
    }
}
