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
            osd.hideDelay = 3000
            osd.touchHideDelay = 300
            osd.toastDelay = 300
            osd.hide(); osd.dismissToast()
            tryVerify(function() { return !findChild(osd, "osdToast").visible && !findChild(osd, "osdHud").visible }, 4000)
        }
        function cleanup() {
            // a failing test must not leak its key side into the next one
            osd.keySide = "right"
            osd.hideDelay = 1500
            osd.touchHideDelay = 2000
            osd.toastDelay = 2000
            ShellState.reset()
            Audio.silentMode = false
            Audio.muted = false
        }

        // the HUD has slid in and stopped bouncing (touch mapping is exact only then)
        function waitIn() {
            tryVerify(function() { return osd.appearValue > 0.99 && !osd.appearing }, 3000)
        }

        // Performance guard: pill and toast sample the OSD's one MaterialBackdrop instead of
        // each blurring on its own while they slide and bounce.
        function test_glassSharesOneBlur() {
            var pill = findChild(osd, "osdHud")
            var toast = findChild(osd, "osdToast")
            verify(pill.sharedBackdrop !== null)
            compare(toast.sharedBackdrop, pill.sharedBackdrop)
            var loose = []
            function walk(it, inPatch) {
                if (it.backdrop !== undefined && it.shared !== undefined && it.kind !== undefined) {
                    if (it.backdrop !== pill.sharedBackdrop)
                        loose.push("patch " + it.kind)
                    inPatch = true
                }
                if (!inPatch && it._rect !== undefined && it.live !== undefined && it.kind !== undefined)
                    loose.push("material " + it.kind)
                for (var i = 0; i < it.children.length; ++i)
                    walk(it.children[i], inPatch)
            }
            walk(osd, false)
            compare(loose, [])
        }

        function test_volumeKeyShowsHud() {
            var hud = findChild(osd, "osdHud")
            tryVerify(function() { return !hud.visible }, 3000)
            osd.hideDelay = 300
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
            osd.hideDelay = 3000
            HardwareKeys.click("volumeDown")
            tryVerify(function() { return hud.x + hud.width <= osd.width }, 2000)
            waitIn()
            verify(hud.x > osd.width / 2)
        }

        function test_dragPillChangesVolume() {
            var hud = findChild(osd, "osdHud")
            osd.touchHideDelay = 400
            Audio.volume = 0.2
            HardwareKeys.click("volumeUp")
            var v0 = Audio.volume
            waitIn()
            var cx = hud.x + hud.width / 2
            var top = hud.y
            // relative: pressing does not jump to the finger
            mousePress(osd, cx, top + hud.height * 0.5)
            fuzzyCompare(Audio.volume, v0, 0.001)
            // 1:1 over the expanded capsule height
            mouseMove(osd, cx, top + hud.height * 0.4)
            mouseMove(osd, cx, top + hud.height * 0.2)
            fuzzyCompare(Audio.volume, v0 + 0.3, 0.02)
            // pill stays while held, beyond both hide delays
            wait(700)
            verify(hud.visible && osd.kind === "volume")
            mouseMove(osd, cx, top - 150)
            compare(Audio.volume, 1.0)
            mouseRelease(osd, cx, top - 150)
            tryCompare(hud, "visible", false, 3000)
            Audio.volume = 0.5
        }

        function test_dragUnmutes() {
            var hud = findChild(osd, "osdHud")
            Audio.muted = true
            osd.show("volume")
            waitIn()
            mousePress(osd, hud.x + hud.width / 2, hud.y + hud.height * 0.6)
            verify(Audio.muted, "a press alone does not unmute")
            mouseMove(osd, hud.x + hud.width / 2, hud.y + hud.height * 0.5)
            mouseMove(osd, hud.x + hud.width / 2, hud.y + hud.height * 0.4)
            verify(!Audio.muted)
            verify(Audio.volume > 0.1)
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

        // ---- toast restyle (overlays spec 7.4, OSD-3)
        function test_toastGeometryAndSlashedBell() {
            var toast = findChild(osd, "osdToast")
            Audio.silentMode = true
            tryVerify(function() { return Math.abs(toast.y - (Theme.statusBarHeight + 6)) < 0.5 }, 2000)
            compare(toast.height, 40)
            verify(findChild(toast, "osdToastSlash").visible, "silent: slashed bell")
            compare(findChild(toast, "osdToastText").font.weight, Font.DemiBold)
            var glyph = findChild(toast, "osdToastGlyph")
            compare(glyph.width, 18)
            var p = glyph.mapToItem(toast, 0, 0)
            fuzzyCompare(p.x, 16, 0.5)                          // 16 pt padding
            Audio.silentMode = false
            verify(!findChild(toast, "osdToastSlash").visible, "ringer on: plain bell")
            osd.dismissToast()
        }
        function test_toastReduceMotionFadesOnly() {
            ShellState.reduceMotion = true
            var toast = findChild(osd, "osdToast")
            osd.toast("Hello", "")
            compare(toast.scale, 1)
            compare(toast.y, Theme.statusBarHeight + 6)
            osd.dismissToast()
            ShellState.reduceMotion = false
        }

        function test_genericToast() {
            osd.toast("Hello", "")
            compare(findChild(osd, "osdToastText").text, "Hello")
            tryCompare(osd, "toastShown", false, 2000)
        }

        function test_brightnessKind() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 300
            osd.show("brightness")
            compare(osd.kind, "brightness")
            verify(hud.visible)
            tryCompare(hud, "visible", false, 3000)
        }

        function test_keySideLeft() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 3000
            osd.keySide = "left"
            tryVerify(function() { return !hud.visible }, 3000)
            HardwareKeys.click("volumeUp")
            // Opacity saturates at 2/3 of the slide, while the pill is still
            // partly off-screen: wait for the slide itself, not the fade.
            tryVerify(function() { return hud.opacity >= 0.99 && hud.x >= 0 }, 2000)
            verify(hud.x < osd.width / 2)
            osd.hide()
            osd.keySide = "right"
            tryVerify(function() { return !hud.visible }, 3000)
        }

        function test_grabDuringHideReturnsPill() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 1200
            osd.show("volume")
            waitIn()
            tryVerify(function() { return hud.opacity < 0.8 && hud.opacity > 0.1 }, 2000)
            var cx = hud.x + hud.width / 2
            mousePress(osd, cx, hud.y + hud.height * 0.5)
            waitIn()
            wait(400)
            verify(hud.visible, "stays while held")
            mouseRelease(osd, cx, hud.y + hud.height * 0.5)
            Audio.volume = 0.5
        }

        function test_overdragStretchesAndSettles() {
            var hud = findChild(osd, "osdHud")
            osd.touchHideDelay = 3000
            HardwareKeys.click("volumeUp")
            waitIn()
            var cx = hud.x + hud.width / 2
            var cap = findChild(hud, "osdCapsule")
            mousePress(osd, cx, hud.y + hud.height * 0.5)
            mouseMove(osd, cx, hud.y + hud.height * 0.3)
            mouseMove(osd, cx, hud.y - 200)
            compare(Audio.volume, 1.0)
            var p0 = cap.mapToItem(osd, 0, 0), p1 = cap.mapToItem(osd, 0, cap.height)
            verify(p1.y - p0.y > cap.height + 2, "stretched past limit " + (p1.y - p0.y) + " " + cap.height)
            mouseRelease(osd, cx, hud.y - 200)
            tryVerify(function() {
                var a = cap.mapToItem(osd, 0, 0), b = cap.mapToItem(osd, 0, cap.height)
                return Math.abs((b.y - a.y) - cap.height) < 0.5 }, 2000)
            Audio.volume = 0.5
        }

        function test_toastTapDismisses() {
            var toast = findChild(osd, "osdToast")
            osd.toastDelay = 5000
            osd.toast("Hello", "")
            tryVerify(function() { return toast.y >= Theme.statusBarHeight - 1 }, 2000)
            mouseClick(osd, toast.x + toast.width / 2, toast.y + toast.height / 2)
            compare(osd.toastShown, false)
            tryCompare(toast, "visible", false, 3000)
        }

        // ------------------------------------------------ triggers (spec 7.1)
        function test_noHudWhileControlCenterOpen() {
            var hud = findChild(osd, "osdHud")
            ShellState.ccOpen = true
            var b = Display.brightness
            Display.brightness = 0.3
            wait(50)
            verify(!hud.visible, "CC brightness drag must not pop the HUD")
            // a volume key while CC is open: the level changes, no HUD
            Audio.volume = 0.5
            HardwareKeys.click("volumeUp")
            verify(Audio.volume > 0.5)
            wait(50)
            verify(!hud.visible)
            ShellState.ccOpen = false
            Display.brightness = b
            Audio.volume = 0.5
        }
        function test_noHudForProgrammaticBrightness() {
            var hud = findChild(osd, "osdHud")
            var b = Display.brightness
            Display.brightness = 0.42   // Settings, auto-brightness, CC: no HUD
            wait(50)
            verify(!hud.visible)
            Display.brightness = b
        }
        function test_noHudWhilePowerSheetOpen() {
            var hud = findChild(osd, "osdHud")
            ShellState.powerMenuOpen = true
            HardwareKeys.click("volumeDown")
            wait(50)
            verify(!hud.visible)
            ShellState.powerMenuOpen = false
            Audio.volume = 0.5
        }
        function test_brightnessKeysStepAndShowHud() {
            var hud = findChild(osd, "osdHud")
            var b = Display.brightness
            Display.brightness = 0.5
            osd.brightnessKey(true)
            fuzzyCompare(Display.brightness, 0.5 + osd.brightnessStep, 0.001)
            compare(osd.kind, "brightness")
            verify(hud.visible)
            osd.brightnessKey(false); osd.brightnessKey(false)
            fuzzyCompare(Display.brightness, 0.5 - osd.brightnessStep, 0.001)
            Display.brightness = b
        }
        function test_openingControlCenterHidesHud() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 5000
            HardwareKeys.click("volumeUp")
            verify(hud.visible)
            ShellState.ccOpen = true
            tryCompare(hud, "visible", false, 3000)
            ShellState.ccOpen = false
            Audio.volume = 0.5
        }

        // ------------------------------------------------ geometry (spec 7.2/7.3)
        function test_compactOnKeysExpandedOnTouch() {
            var hud = findChild(osd, "osdHud")
            var cap = findChild(hud, "osdCapsule")
            osd.hideDelay = 3000
            HardwareKeys.click("volumeUp")
            waitIn()
            compare(cap.width, 10)
            compare(cap.height, 148)
            // outer edge 6 pt from the screen edge once it has slid in
            var p
            tryVerify(function() { p = cap.mapToItem(osd, cap.width, 0); return Math.abs(osd.width - p.x - 6) < 0.5 }, 3000)
            // aligned with the volume keys
            var c = cap.mapToItem(osd, 0, cap.height / 2)
            fuzzyCompare(c.y, osd.keysCenterY, 1)
            mousePress(osd, p.x - 5, c.y)
            tryCompare(cap, "width", 48, 2000)
            tryCompare(cap, "height", 180, 2000)
            // grows toward the centre: outer edge now 12 pt in
            p = cap.mapToItem(osd, cap.width, 0)
            fuzzyCompare(osd.width - p.x, 12, 0.5)
            mouseRelease(osd, p.x - 20, c.y)
            tryCompare(cap, "width", 10, 2000)
            Audio.volume = 0.5
        }
        function test_noKeyHapticsAndOneRigidAtLimit() {
            osd.hideDelay = 3000
            Audio.volume = 0.5
            var n = Haptics.eventCount
            HardwareKeys.click("volumeUp")
            compare(Haptics.eventCount, n, "no haptic for a plain key press")
            Audio.volume = 1.0
            HardwareKeys.click("volumeUp")
            compare(Haptics.eventCount, n + 1)
            compare(Haptics.lastEvent, "impact-rigid")
            HardwareKeys.click("volumeUp")
            compare(Haptics.eventCount, n + 1, "one haptic per limit arrival")
            HardwareKeys.click("volumeDown")
            HardwareKeys.click("volumeUp")
            HardwareKeys.click("volumeUp")
            compare(Haptics.eventCount, n + 2, "leaving and coming back arms it again")
            Audio.volume = 0.5
        }
        function test_limitPressStretches() {
            var hud = findChild(osd, "osdHud")
            var cap = findChild(hud, "osdCapsule")
            osd.hideDelay = 3000
            Audio.volume = 1.0
            osd.show("volume")
            waitIn()
            HardwareKeys.click("volumeUp")
            var a = cap.mapToItem(osd, 0, 0), b = cap.mapToItem(osd, 0, cap.height)
            verify(b.y - a.y > cap.height * 1.03, "stretches along its length")
            tryVerify(function() {
                var a2 = cap.mapToItem(osd, 0, 0), b2 = cap.mapToItem(osd, 0, cap.height)
                return Math.abs((b2.y - a2.y) - cap.height) < 0.5 }, 2000)
            Audio.volume = 0.5
        }
        function test_touchHideDelayAfterLift() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 1200
            osd.touchHideDelay = 900
            HardwareKeys.click("volumeUp")
            waitIn()
            var cx = hud.x + hud.width - 20, cy = hud.y + hud.height / 2
            mousePress(osd, cx, cy)
            mouseRelease(osd, cx, cy)
            wait(500)
            verify(osd.kind === "volume" && hud.opacity > 0.9, "lingers after the finger lifts")
            tryCompare(hud, "visible", false, 3000)
            Audio.volume = 0.5
        }
        function test_flickTowardEdgeHides() {
            var hud = findChild(osd, "osdHud")
            osd.hideDelay = 5000
            HardwareKeys.click("volumeUp")
            waitIn()
            var x = hud.x + 20, y = hud.y + hud.height / 2
            mousePress(osd, x, y)
            mouseMove(osd, x + 10, y, 10); mouseMove(osd, x + 25, y, 10); mouseMove(osd, x + 40, y, 10)
            mouseRelease(osd, x + 40, y, Qt.LeftButton, Qt.NoModifier, 5)
            tryCompare(hud, "visible", false, 3000)
            Audio.volume = 0.5
        }

        function test_silentBadgeOnPill() {
            var badge = findChild(osd, "osdSilentBadge")
            Audio.silentMode = true
            osd.show("volume")
            verify(badge.visible)
            osd.show("brightness")
            verify(!badge.visible)
            Audio.silentMode = false
        }
    }
}
