import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services

TestCase {
    name: "Services"

    function test_allFacadesExistInMock() {
        var all = [Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Telephony, Flashlight]
        for (var i = 0; i < all.length; ++i) {
            verify(all[i] !== null)
            compare(all[i].backend, "mock")
        }
        verify(Registry.has("Battery"))
        verify(Registry.has("Audio"))
    }

    function test_mockValuesAreWritable() {
        Battery.level = 0.1
        compare(Battery.level, 0.1)
        Battery.level = 0.82
        Network.wifiEnabled = false
        compare(Network.wifiEnabled, false)
        Network.wifiEnabled = true
        verify(Network.accessPoints.length > 0)
        verify(Bluetooth.devices.length > 0)
    }

    function test_volumeKeysDriveAudio() {
        Audio.volume = 0.5
        HardwareKeys.click("volumeUp")
        fuzzyCompare(Audio.volume, 0.5 + Audio.step, 1e-6)
        HardwareKeys.click("volumeDown")
        fuzzyCompare(Audio.volume, 0.5, 1e-6)
        Audio.volume = 1.0
        Audio.volumeUp()
        compare(Audio.volume, 1.0)
        Audio.volume = 0.5
    }

    function test_mediaToggle() {
        var playing = Media.playing
        Media.playPause()
        compare(Media.playing, !playing)
        Media.playPause()
    }
}
