import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.LockScreen

// A short screen (360 x 640): the passcode pad scales so every control is on the screen.
Item {
    id: root
    width: 360
    height: 640

    PasscodePad {
        id: pad
        anchors.fill: parent
        emergencyAvailable: true
        optionsAvailable: false
    }
    SignalSpy { id: cancelSpy; target: pad; signalName: "cancelled" }

    TestCase {
        name: "LockPadSmall"
        when: windowShown

        function init() { pad.clear(); pad.variableLength = false; pad.digits = 6; cancelSpy.clear() }

        function bottomOf(name) {
            var it = findChild(pad, name)
            verify(it, name)
            return it.mapToItem(root, 0, it.height).y
        }
        function test_everythingOnScreen() {
            verify(bottomOf("passcodeCancel") <= root.height)
            verify(bottomOf("passcodeEmergency") <= root.height)
            verify(bottomOf("key0") <= root.height - 20)
            verify(findChild(pad, "key1").width < 78, "keys shrink on a short screen")
            // the bottom row sits below the keypad, not over it
            var keypad = findChild(pad, "passcodeKeypad")
            verify(findChild(pad, "passcodeCancel").mapToItem(root, 0, 0).y >= keypad.mapToItem(root, 0, keypad.height).y)
        }
        function test_cancelTapWorks() {
            var c = findChild(pad, "passcodeCancel")
            var p = c.mapToItem(root, c.width / 2, c.height / 2)
            mouseClick(root, p.x, p.y)
            compare(cancelSpy.count, 1)
        }
        function test_longCustomCodeDotsFit() {
            pad.variableLength = true
            for (var i = 0; i < 32; ++i)
                pad.press("5")
            wait(50)
            var dots = findChild(pad, "passcodeDots")
            var left = dots.mapToItem(root, 0, 0).x
            verify(left >= 0 && left + dots.width <= root.width, "dots inside: " + left + " " + dots.width)
        }
    }
}
