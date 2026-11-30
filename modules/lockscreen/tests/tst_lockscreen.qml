import QtQuick
import QtTest
import Tessera.Core
import Tessera.LockScreen

Item {
    id: root
    width: 393
    height: 851

    LockScreen { id: lock; anchors.fill: parent }

    TestCase {
        name: "LockScreen"
        when: windowShown

        function init() { ShellState.reset() }

        function test_visibleOnlyWhenLocked() {
            verify(!lock.visible)
            ShellState.locked = true
            verify(lock.visible)
            compare(findChild(lock, "lockClock").text, Clock.time)
        }

        function test_swipeUpUnlocks() {
            ShellState.locked = true
            mousePress(root, 196, 840)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 840 - i * 20)
                wait(5)
            }
            mouseRelease(root, 196, 640)
            verify(!ShellState.locked)
        }

        function test_shortSwipeStaysLocked() {
            ShellState.locked = true
            mousePress(root, 196, 840)
            mouseMove(root, 196, 830)
            mouseMove(root, 196, 820)
            wait(300) // slow: no fling
            mouseMove(root, 196, 815)
            wait(100)
            mouseRelease(root, 196, 815)
            verify(ShellState.locked)
        }
    }
}
