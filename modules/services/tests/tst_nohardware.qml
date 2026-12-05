// TESSERA_FAKE_CAPS: ambientLight=0,proximity=0,accelerometer=0
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services

// A phone without an ambient light sensor, proximity sensor or accelerometer: the services stay
// manual, never wait for sensor data and never turn the panel dark by themselves.
TestCase {
    name: "ServicesNoHardware"
    when: windowShown

    function test_capsAreAbsent() {
        compare(DeviceCapabilities.hasAmbientLight, false)
        compare(DeviceCapabilities.hasProximity, false)
        compare(DeviceCapabilities.hasAccelerometer, false)
    }

    function test_autoBrightnessCannotBeEnabled() {
        Display.autoBrightness = true
        compare(Display.autoBrightness, false)
        Display.brightness = 0.4
        compare(Display.brightness, 0.4)
    }

    function test_proximityNeverBlanksACall() {
        verify(!Display.simulateProximity(true))
        compare(Display.proximitySensor, false)
        Telephony.dial("5550100")
        tryCompare(Telephony, "callState", "dialing")
        compare(Display.blankedByProximity, false)
        Telephony.hangup()
        tryCompare(Telephony, "callState", "idle")
    }

    function test_rotationIsUnavailableAndStaysPortrait() {
        compare(Rotation.available, false)
        compare(Rotation.orientation, 0)
        compare(ShellState.orientation, 0)
    }
}
