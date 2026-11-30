import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppSwitcher

Item {
    id: root
    width: 393
    height: 851

    AppWindowLayer { id: layer; anchors.fill: parent }
    AppSwitcher { id: switcher; anchors.fill: parent }

    TestCase {
        name: "AppSwitcher"
        when: windowShown

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }
        function cleanup() { AppWindowModel.closeAll() }

        function test_windowSizeFollowsAppArea() {
            compare(AppWindowModel.windowSize.width, Theme.appArea.width)
            compare(AppWindowModel.windowSize.height, Theme.appArea.height)
        }

        function test_homeIndicatorOnlyWithApp() {
            var pill = findChild(switcher, "homeIndicator")
            verify(pill)
            verify(!pill.visible)
            AppModel.launch("org.tessera.mock.notes")
            verify(pill.visible)
        }

        function test_swipeUpGoesHome() {
            AppModel.launch("org.tessera.mock.notes")
            verify(ShellState.appVisible)
            mousePress(root, 196, 845)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            mouseRelease(root, 196, 695)
            compare(AppWindowModel.activeWindowId, -1)
            verify(!ShellState.appVisible)
            compare(AppWindowModel.count, 1) // still running
        }
    }
}
