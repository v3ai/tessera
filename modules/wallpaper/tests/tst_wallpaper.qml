import QtQuick
import QtTest
import Tessera.Core
import Tessera.Wallpaper

Item {
    width: 393
    height: 851

    Wallpaper { id: home; anchors.fill: parent }
    Wallpaper { id: lock; anchors.fill: parent; variant: "lock" }

    TestCase {
        name: "Wallpaper"
        when: windowShown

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
    }
}
