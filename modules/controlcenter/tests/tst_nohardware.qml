// TESSERA_FAKE_CAPS: ambientLight=0,accelerometer=0
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.ControlCenter

// Control Center on a phone without an accelerometer and without an ambient light sensor.
Item {
    id: root
    width: 393
    height: 851

    ControlCenter { id: cc; anchors.fill: parent }

    TestCase {
        name: "ControlCenterNoHardware"
        when: windowShown

        function findChild(it, name) {
            if (!it)
                return null
            if (it.objectName === name)
                return it
            for (var i = 0; i < it.children.length; ++i) {
                var r = findChild(it.children[i], name)
                if (r)
                    return r
            }
            return null
        }
        function init() {
            ShellState.reset()
            ShellState.setupComplete = true
        }
        function cleanup() {
            ShellState.ccOpen = false
            tryVerify(function () { return !cc.animating && cc.shown === 0 })
        }
        function openCC() {
            ShellState.ccOpen = true
            tryVerify(function () { return !cc.animating && cc.shown === 1 })
        }

        function test_noRotationLockWithoutAnAccelerometer() {
            openCC()
            verify(findChild(cc, "rotationTile"))
            compare(findChild(cc, "rotationTile").visible, false)
            verify(findChild(cc, "dndTile").visible, "the other tiles stay")
            // no hole: the ringer centres over the two columns the DND capsule spans
            var rg = findChild(cc, "ringerTile")
            var dn = findChild(cc, "dndTile")
            fuzzyCompare(rg.x + rg.width / 2, dn.x + dn.width / 2, 0.01)
        }

        function test_noAutoBrightnessWithoutALightSensor() {
            openCC()
            var s = findChild(cc, "brightnessSlider")
            var p = s.mapToItem(root, s.width / 2, s.height / 2)
            mousePress(root, p.x, p.y)
            tryVerify(function () { return cc.expanded }, 2000)
            mouseRelease(root, p.x, p.y)
            var ex = findChild(cc, "ccSliderExpanded")
            tryVerify(function () { return ex.visible && !cc.animating }, 3000)
            verify(findChild(ex, "appearanceToggle").visible)
            compare(findChild(ex, "autoBrightnessToggle").visible, false)
            compare(Display.autoBrightness, false)
        }

        function test_flashlightWithoutALedIsDisabled() {
            var was = Flashlight.available
            Flashlight.available = false
            openCC()
            var t = findChild(cc, "flashlightTile")
            verify(t.dimmed)
            compare(t.Accessible.description, "Not available on this phone")
            var p = t.mapToItem(root, t.width / 2, t.height / 2)
            mouseClick(root, p.x, p.y)
            compare(Flashlight.on, false)
            Flashlight.available = was
        }
    }
}
