import QtQuick
import QtTest
import Tessera.Core
import Tessera.Search

Item {
    id: root
    width: 393
    height: 851

    SearchOverlay { id: search; anchors.fill: parent }

    TestCase {
        name: "Search"
        when: windowShown

        function init() { ShellState.reset() }

        function test_followsState() {
            verify(!search.visible)
            ShellState.searchProgress = 0.5
            verify(search.visible)
            compare(search.opacity, 0.5)
            ShellState.searchProgress = 0
            ShellState.searchOpen = true
            compare(search.opacity, 1)
        }
        function test_tapDismisses() {
            ShellState.searchOpen = true
            mouseClick(root, 196, 700)
            verify(!ShellState.searchOpen)
        }
    }
}
