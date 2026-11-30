import QtQuick
import QtTest
import Tessera.Core
import Tessera.Notifications

Item {
    id: root
    width: 393
    height: 851

    NotificationCenter { id: nc; anchors.fill: parent }
    NotificationBanners { anchors.fill: parent }
    SignalSpy { id: postedSpy; target: NotificationStore; signalName: "posted" }

    TestCase {
        name: "Notifications"
        when: windowShown

        function init() { ShellState.reset() }

        function test_storeApi() {
            verify(NotificationStore.count >= 2) // mock seed
            var before = NotificationStore.count
            var id = NotificationStore.notify("Tests", "Hello", "World", "", "org.example.Test")
            compare(NotificationStore.count, before + 1)
            compare(postedSpy.count, 1)
            compare(NotificationStore.model.get(0).summary, "Hello")
            NotificationStore.dismiss(id)
            compare(NotificationStore.count, before)
        }

        function test_pullDownFromTopLeftOpensCenter() {
            mousePress(root, 60, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(5)
            }
            mouseRelease(root, 60, 260)
            verify(ShellState.ncOpen)
        }

        function test_disabledWhileLocked() {
            ShellState.locked = true
            mousePress(root, 60, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 60, 10 + i * 25)
                wait(5)
            }
            mouseRelease(root, 60, 260)
            verify(!ShellState.ncOpen)
        }
    }
}
