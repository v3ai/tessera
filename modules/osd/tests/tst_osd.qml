import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Osd

Item {
    width: 393
    height: 851

    Osd { id: osd; anchors.fill: parent }

    TestCase {
        name: "Osd"
        when: windowShown

        function test_volumeKeyShowsHud() {
            var hud = findChild(osd, "osdHud")
            verify(!hud.visible)
            var before = Audio.volume
            HardwareKeys.click("volumeUp")
            verify(Audio.volume > before)
            verify(hud.visible)
            compare(osd.kind, "volume")
            tryCompare(hud, "visible", false, 3000)
            Audio.volume = before
        }
    }
}
