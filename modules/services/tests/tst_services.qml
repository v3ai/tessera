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

    function test_mockSettersClampAndNotify() {
        var oldV = Audio.volume
        Audio.volume = 1.7
        compare(Audio.volume, 1.0)
        Audio.volume = -3
        compare(Audio.volume, 0.0)
        Audio.volume = oldV
        Audio.silentMode = true
        verify(Audio.silentMode)
        Audio.silentMode = false
        verify(Audio.available)

        Display.brightness = 0.25
        compare(Display.brightness, 0.25)
        Display.brightness = 0.6
        Display.autoBrightness = true
        verify(Display.autoBrightness)
        Display.autoBrightness = false

        verify(Flashlight.available)
        Flashlight.on = true
        verify(Flashlight.on)
        Flashlight.intensity = 0.5
        compare(Flashlight.intensity, 0.5)
        Flashlight.intensity = 1.0
        Flashlight.on = false
        verify(!Flashlight.on)
    }

    function test_mockMediaSeekAndRotationUntouched() {
        Media.seek(100)
        compare(Media.position, 100)
        Media.seek(9999)
        compare(Media.position, Media.length)
        Media.seek(42)
        compare(Rotation.orientation, 0)
        verify(Rotation.available)
    }
}
