import QtQuick
import QtTest
import Tessera.Core
import Tessera.HomeScreen

Item {
    id: root
    width: 393
    height: 851

    HomeScreen { id: home; anchors.fill: parent }
    SignalSpy { id: launchSpy; target: home; signalName: "launchRequested" }

    TestCase {
        name: "HomeScreen"
        when: windowShown

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
            launchSpy.clear()
        }
        function cleanup() { AppWindowModel.closeAll() }

        function test_tapIconLaunchesApp() {
            // first icon of the grid (mock "Phone")
            mouseClick(root, 16 + (root.width - 32) / 8, Theme.safeArea.top + 12 + 35)
            compare(launchSpy.count, 1)
            compare(launchSpy.signalArguments[0][0], "org.tessera.mock.phone")
            compare(AppWindowModel.count, 1)
            compare(ShellState.foregroundAppId, "org.tessera.mock.phone")
            compare(ShellState.launchingAppId, "org.tessera.mock.phone")
            verify(ShellState.launchOrigin.width > 0)
        }

        function test_iconRectForCloseZoom() {
            compare(Registry.object("homescreen"), home)
            mouseClick(root, 16 + (root.width - 32) / 8, Theme.safeArea.top + 12 + 35)
            const r = home.iconRect("org.tessera.mock.phone")
            verify(r.width > 0)
            compare(r, ShellState.launchOrigin)
            compare(home.iconRect("org.example.not-installed").width, 0)
        }
    }
}
