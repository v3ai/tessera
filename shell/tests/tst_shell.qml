import QtQuick
import QtTest
import Tessera.Core
import Tessera.Shell

Item {
    id: root
    width: 393
    height: 851

    Main { id: shell; anchors.fill: parent }

    TestCase {
        name: "Shell"
        when: windowShown

        readonly property var expectedOrder: ["wallpaper", "homescreen", "appwindows", "search", "appswitcher",
            "lockscreen", "notificationcenter", "statusbar", "banners", "controlcenter", "osd", "power",
            "setup", "keyboard", "touches"]

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }
        function cleanup() { AppWindowModel.closeAll() }

        function slotZ(name) {
            var s = findChild(shell, "slot." + name)
            verify(s, "slot " + name + " missing")
            verify(s.item !== null, "slot " + name + " did not load")
            // underlay slots are children of the underlay item (z 0)
            return s.parent.objectName === "underlay" ? s.z - 1000 : s.z
        }

        function test_allSlotsLoadedInOrder() {
            var last = -1e9
            for (var i = 0; i < expectedOrder.length; ++i) {
                var z = slotZ(expectedOrder[i])
                verify(z > last, expectedOrder[i] + " is out of z-order")
                last = z
                verify(Registry.has("slot." + expectedOrder[i]))
            }
        }

        function test_backdropsWired() {
            compare(Backdrops.underlay, findChild(shell, "underlay"))
            compare(Backdrops.wallpaper, findChild(shell, "slot.wallpaper").item)
        }

        function test_launchAndGoHomeEndToEnd() {
            AppModel.launch("org.tessera.mock.music")
            verify(ShellState.appVisible)
            mousePress(root, 196, 845)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            mouseRelease(root, 196, 695)
            verify(!ShellState.appVisible)
        }

        function test_homeKey() {
            AppModel.launch("org.tessera.mock.music")
            HardwareKeys.click("home")
            verify(!ShellState.appVisible)
        }
    }
}
