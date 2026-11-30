import QtQuick
import QtTest
import Tessera.Core
import Tessera.Setup

Item {
    id: root
    width: 393
    height: 851

    SetupAssistant { id: setup; anchors.fill: parent }

    TestCase {
        name: "Setup"
        when: windowShown

        function init() { ShellState.reset() }

        function test_shownUntilComplete() {
            verify(!setup.visible) // mock sessions start "set up"
            ShellState.setupComplete = false
            verify(setup.visible)
            var button = findChild(setup, "getStarted")
            var p = button.mapToItem(root, button.width / 2, button.height / 2)
            mouseClick(root, p.x, p.y)
            verify(ShellState.setupComplete)
            verify(!setup.visible)
        }
    }
}
