import QtQuick
import QtTest
import Tessera.Core
import Tessera.Wallpaper

Item {
    width: 393
    height: 851

    Wallpaper { id: home; anchors.fill: parent }
    Wallpaper { id: lock; anchors.fill: parent; variant: "lock" }
    // Untouched instance: dim/zoom keep their automatic ShellState bindings.
    Wallpaper { id: auto; anchors.fill: parent }

    TestCase {
        name: "Wallpaper"
        when: windowShown

        function init() { ShellState.reset() }
        function cleanup() { ShellState.reset() }

        function test_api() {
            compare(home.variant, "home")
            compare(lock.variant, "lock")
            compare(home.dim, 0)
            compare(home.zoom, 1.0)
        }
        function test_dim() {
            home.dim = 0.5
            var veil = home.children[home.children.length - 1]
            verify(veil.visible)
            compare(veil.opacity, 0.5)
            home.dim = 0
            verify(!veil.visible)
        }
        function test_autoDimFollowsShellState() {
            compare(auto.dim, 0)
            ShellState.folderOpen = true
            tryVerify(() => Math.abs(auto.dim - 0.35) < 0.01, 3000)
            ShellState.folderOpen = false
            tryVerify(() => auto.dim < 0.01, 3000)
            // Finger-driven: follows searchProgress 1:1.
            ShellState.searchProgress = 0.5
            fuzzyCompare(auto.dim, 0.15, 0.001)
            ShellState.searchProgress = 0
            compare(lock.dim, 0) // the lock variant never auto-dims
        }
        function test_autoZoom() {
            compare(auto.zoom, 1.0)
            ShellState.locked = true
            ShellState.lockProgress = 0
            fuzzyCompare(auto.zoom, 1.1, 0.001)
            ShellState.lockProgress = 0.5
            fuzzyCompare(auto.zoom, 1.05, 0.001)
            ShellState.locked = false
            compare(auto.zoom, 1.0)
            AppWindowModel.addMockWindow("org.tessera.mock.notes")
            tryVerify(() => Math.abs(auto.zoom - 1.1) < 0.01, 3000)
            AppWindowModel.closeAll()
            tryVerify(() => Math.abs(auto.zoom - 1.0) < 0.01, 3000)
        }
    }
}
