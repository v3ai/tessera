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

        function init() {
            ShellState.reset()
            Audio.muted = false
            Audio.silentMode = false
            osd.hideDelay = 300
            osd.toastDelay = 300
            wait(50)
        }
        function cleanup() {
            osd.hideDelay = 1500
            osd.toastDelay = 2000
            ShellState.reset()
            Audio.silentMode = false
            Audio.muted = false
        }

        function test_volumeKeyShowsHud() {
            var hud = findChild(osd, "osdHud")
            tryVerify(function() { return !hud.visible }, 3000)
            var before = Audio.volume
            HardwareKeys.click("volumeUp")
            verify(Audio.volume > before)
            verify(hud.visible)
            compare(osd.kind, "volume")
            tryCompare(hud, "visible", false, 3000)
            compare(osd.kind, "")
            Audio.volume = before
        }

        function test_pillSlidesInFromRightEdge() {
            var hud = findChild(osd, "osdHud")
            tryVerify(function() { return !hud.visible }, 3000)
            HardwareKeys.click("volumeDown")
            tryVerify(function() { return hud.x + hud.width <= osd.width }, 2000)
            tryVerify(function() { return hud.opacity >= 0.99 }, 2000)
            verify(hud.x > osd.width / 2)
        }

        function test_pillGrowsWhileKeyHeldAndOnRepeat() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 3000
            HardwareKeys.simulate("volumeUp", true)
            tryVerify(function() { return hud.grown }, 500)
            wait(400)
            verify(hud.grown, "stays grown while held")
            HardwareKeys.simulate("volumeUp", false)
            tryVerify(function() { return !hud.grown }, 1000)
            Audio.volume = 0.5
        }

        function test_dragPillChangesVolume() {
            var hud = findChild(osd, "osdHud")
            var touch = findChild(osd, "osdPillTouch")
            osd.hideDelay = 400
            Audio.volume = 0.2
            HardwareKeys.click("volumeUp")
            tryVerify(function() { return hud.opacity >= 0.99 }, 2000)
            var cx = hud.x + hud.width / 2
            var top = hud.y
            // press at the middle, drag to near the top (1:1)
            mousePress(osd, cx, top + hud.height * 0.5)
            fuzzyCompare(Audio.volume, 0.5, 0.02)
            mouseMove(osd, cx, top + hud.height * 0.25)
            mouseMove(osd, cx, top + hud.height * 0.2)
            fuzzyCompare(Audio.volume, 0.8, 0.02)
            // pill stays while held, beyond hideDelay
            wait(700)
            verify(hud.visible && osd.kind === "volume")
            mouseMove(osd, cx, top - 50)
            compare(Audio.volume, 1.0)
            mouseRelease(osd, cx, top - 50)
            tryCompare(hud, "visible", false, 3000)
            Audio.volume = 0.5
        }

        function test_dragUnmutes() {
            var hud = findChild(osd, "osdHud")
            Audio.muted = true
            HardwareKeys.click("volumeUp")
            tryVerify(function() { return hud.opacity >= 0.99 }, 2000)
            mousePress(osd, hud.x + hud.width / 2, hud.y + hud.height * 0.4)
            verify(!Audio.muted)
            mouseRelease(osd, hud.x + hud.width / 2, hud.y + hud.height * 0.4)
            Audio.volume = 0.5
        }

        function test_silentModeToast() {
            var toast = findChild(osd, "osdToast")
            verify(!toast.visible)
            Audio.silentMode = true
            verify(toast.visible)
            compare(osd.toastText, "Silent mode")
            tryVerify(function() { return toast.y >= Theme.statusBarHeight - 1 }, 2000)
            tryCompare(toast, "visible", false, 4000)
            Audio.silentMode = false
            compare(osd.toastText, "Ringer on")
        }

        function test_orientationLockToast() {
            ShellState.rotationLocked = true
            compare(osd.toastText, "Orientation lock on")
            verify(osd.toastShown)
            ShellState.rotationLocked = false
            compare(osd.toastText, "Orientation lock off")
        }

        function test_genericToast() {
            osd.toast("Hello", "")
            compare(findChild(osd, "osdToastText").text, "Hello")
            tryCompare(osd, "toastShown", false, 2000)
        }

        function test_brightnessKind() {
            var hud = findChild(osd, "osdHud")
            osd.show("brightness")
            compare(osd.kind, "brightness")
            verify(hud.visible)
            tryCompare(hud, "visible", false, 3000)
        }
    }
}
