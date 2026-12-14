import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Power
import Tessera.Voice
import Tessera.Notifications
import Tessera.Shell

Item {
    id: root
    width: 393
    height: 851

    Main { id: shell; anchors.fill: parent }

    Component {
        id: wakeSpy
        Item {
            property int count: 0
            property string lastReason
            Connections {
                target: ShellState
                function onWakeRequested(reason) { count++; lastReason = reason }
            }
        }
    }

    TestCase {
        name: "Shell"
        when: windowShown

        readonly property var expectedOrder: ["wallpaper", "homescreen", "appwindows", "search", "appswitcher",
            "lockscreen", "voice", "notificationcenter", "call", "statusbar", "banners", "controlcenter", "osd", "power",
            "setup", "keyboard", "touches"]

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }
        function cleanup() { AppWindowModel.closeAll() }

        function slotZ(name) {
            var s = findChild(shell, "slot." + name)
            verify(s, "slot " + name + " missing")
            verify(s.item !== null, "slot " + name + " did not load")
            // underlay slots are children of the underlay item (z 0); the wallpaper slot sits in
            // its clip item there (Main.wallpaperClip).
            if (s.parent.objectName === "wallpaperClip")
                return s.parent.z - 1000
            return s.parent.objectName === "underlay" ? s.z - 1000 : s.z
        }

        // A client on screen with an idle inhibitor (video) must hold PowerController's inhibit.
        function test_windowIdleInhibitHoldsPower() {
            PowerController.idleInhibitors = 0
            const a = AppWindowModel.addMockWindow("org.example.video")
            AppWindowModel.setIdleInhibit(a, true)
            compare(AppWindowModel.idleInhibitors, 1)
            compare(PowerController.idleInhibitors, 1)
            // Sent home: no longer on screen, no longer inhibiting.
            AppWindowModel.minimizeAll()
            compare(PowerController.idleInhibitors, 0)
            AppWindowModel.activate(a)
            compare(PowerController.idleInhibitors, 1)
            // Behind the lock screen the video is not visible: the lock screen
            // must time out and the phone may suspend. Unlocking restores it.
            ShellState.locked = true
            compare(AppWindowModel.idleInhibitors, 0)
            compare(PowerController.idleInhibitors, 0)
            ShellState.locked = false
            compare(PowerController.idleInhibitors, 1)
            // Window destroyed while inhibiting.
            AppWindowModel.close(a)
            compare(AppWindowModel.idleInhibitors, 0)
            compare(PowerController.idleInhibitors, 0)
        }

        // Under the resting lock screen the home wallpaper is clipped to a point (not hidden: its
        // cached layers must survive), and is whole again as soon as the lock screen lifts or
        // glass captures the underlay.
        function test_homeWallpaperIsNotDrawnUnderTheRestingLockScreen() {
            var clip = findChild(shell, "wallpaperClip")
            var slot = findChild(shell, "slot.wallpaper")
            verify(clip && slot)
            ShellState.locked = false
            tryVerify(function() { return !clip.clip })
            compare(clip.width, shell.width)
            compare(clip.height, shell.height)
            ShellState.locked = true
            ShellState.lockProgress = 0
            tryVerify(function() { return clip.clip }, 3000)
            compare(clip.width, 1)
            compare(clip.height, 1)
            compare(slot.width, shell.width)            // the wallpaper keeps its size and layers
            compare(slot.height, shell.height)
            verify(slot.item.visible)
            ShellState.lockProgress = 0.3               // the unlock swipe: home shows below
            verify(!clip.clip)
            compare(clip.width, shell.width)
            ShellState.lockProgress = 0
            verify(clip.clip)
            Backdrops.underlayUsers += 1                // Control Center over the lock screen
            verify(!clip.clip)
            Backdrops.underlayUsers -= 1
            verify(clip.clip)
            ShellState.locked = false
            verify(!clip.clip)
        }

        // Vera: slot "voice" sits above apps and the lock screen, below the call UI and the power menu.
        // Holding power starts her, power + volume up opens the power menu; voice.pressPower off puts
        // the old long press back; "Hey Vera" follows the setting, the screen, setup and calls.
        function turnVeraOn() {
            ExternalSettings.writeJson("voice.enabled", true)
            tryCompare(LiveSettings, "voiceEnabled", true, 3000 * Session.timeoutScale)
        }
        // As it comes: the assistant is off, holding power is the power menu and nothing listens.
        function test_assistantIsOffByDefault() {
            verify(ExternalSettings.begin())
            ShellState.setupComplete = true
            HardwareKeys.longPressMs = 60
            compare(LiveSettings.voiceEnabled, false)
            verify(!VoiceEngine.wakeWordEnabled)
            holdPower()
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            ShellState.powerMenuOpen = false
            HardwareKeys.longPressMs = 600
            ExternalSettings.end()
        }
        function test_voiceSlotAndTriggers() {
            const slot = findChild(shell, "slot.voice")
            verify(slot)
            verify(slot.item !== null)
            verify(slot.z > slotZ("lockscreen") && slot.z > slotZ("appwindows"))
            verify(slot.z < slotZ("call") && slot.z < slotZ("power"))
            const vera = findChild(shell, "voiceOverlay")
            verify(vera)
            verify(ExternalSettings.begin())
            turnVeraOn()
            ShellState.setupComplete = true
            HardwareKeys.longPressMs = 60
            // hold power: Vera, not the power menu
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "voiceOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.powerMenuOpen)
            compare(VoiceEngine.state, "listening")
            HardwareKeys.simulate("power", false)
            vera.controller.close(false)
            tryCompare(ShellState, "voiceOpen", false, 3000 * Session.timeoutScale)
            // power + volume up: the power menu
            HardwareKeys.simulate("power", true)
            HardwareKeys.simulate("volumeUp", true)
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            HardwareKeys.simulate("volumeUp", false)
            HardwareKeys.simulate("power", false)
            ShellState.powerMenuOpen = false
            // voice.pressPower off: the long press opens the power menu again
            ExternalSettings.writeJson("voice.pressPower", false)
            tryCompare(LiveSettings, "voicePressPower", false, 3000 * Session.timeoutScale)
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            HardwareKeys.simulate("power", false)
            ShellState.powerMenuOpen = false
            ExternalSettings.writeJson("voice.pressPower", true)
            tryCompare(LiveSettings, "voicePressPower", true, 3000 * Session.timeoutScale)
            HardwareKeys.longPressMs = 600
            ExternalSettings.end()
        }

        // Power off must stay reachable: a second long press while Vera is up, a call, a locked phone with
        // "Allow Vera When Locked" off, and a missing speech engine all give the long press to the power menu.
        function holdPower() {
            HardwareKeys.simulate("power", true)
            wait(250)                                    // longPressMs is 60 here
            HardwareKeys.simulate("power", false)
        }
        function test_longPressWhileVeraIsUpOpensThePowerMenu() {
            verify(ExternalSettings.begin())
            turnVeraOn()
            ShellState.setupComplete = true
            HardwareKeys.longPressMs = 60
            holdPower()
            verify(ShellState.voiceOpen)
            verify(!ShellState.powerMenuOpen)
            holdPower()                                  // again, with the overlay up
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            tryCompare(ShellState, "voiceOpen", false, 3000 * Session.timeoutScale)
            ShellState.powerMenuOpen = false
            // and while she shows an error card
            findChild(shell, "voiceOverlay").controller.open("button")
            findChild(shell, "voiceOverlay").controller._fail("Speech recognition is not installed.", true)
            holdPower()
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            ShellState.powerMenuOpen = false
            HardwareKeys.longPressMs = 600
            ExternalSettings.end()
        }
        function test_longPressOpensThePowerMenuWhenVeraCannotRun() {
            verify(ExternalSettings.begin())
            turnVeraOn()
            ShellState.setupComplete = true
            HardwareKeys.longPressMs = 60
            ShellState.callActive = true
            holdPower()
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            ShellState.powerMenuOpen = false
            ShellState.callActive = false
            ExternalSettings.writeJson("voice.whenLocked", false)
            tryCompare(LiveSettings, "voiceWhenLocked", false, 3000 * Session.timeoutScale)
            ShellState.locked = true
            holdPower()
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            ShellState.powerMenuOpen = false
            ExternalSettings.writeJson("voice.whenLocked", true)
            HardwareKeys.longPressMs = 600
            ExternalSettings.end()
        }
        function test_longPressOpensThePowerMenuWhenTheEngineIsUnavailable() {
            if (typeof VoiceEngine.mockSetAvailable !== "function")
                skip("needs VoiceEngine.mockSetAvailable")
            verify(ExternalSettings.begin())
            turnVeraOn()
            ShellState.setupComplete = true
            HardwareKeys.longPressMs = 60
            VoiceEngine.mockSetAvailable(false, "Speech recognition is not installed.")
            holdPower()
            tryCompare(ShellState, "powerMenuOpen", true, 3000 * Session.timeoutScale)
            verify(!ShellState.voiceOpen)
            ShellState.powerMenuOpen = false
            VoiceEngine.mockSetAvailable(true, "")
            HardwareKeys.longPressMs = 600
            ExternalSettings.end()
        }

        function test_wakeWordFollowsSettingScreenSetupAndCalls() {
            verify(ExternalSettings.begin())
            turnVeraOn()
            const within = 3000 * Session.timeoutScale
            ShellState.setupComplete = true
            ShellState.locked = false
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            ShellState.screenOn = false
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            ShellState.screenOn = true
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            ShellState.callActive = true
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            ShellState.callActive = false
            ShellState.setupComplete = false
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            ShellState.setupComplete = true
            ExternalSettings.writeJson("voice.wakeWord", false)
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            ExternalSettings.writeJson("voice.wakeWord", true)
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            // locked: only with "Allow Vera When Locked"
            ShellState.locked = true
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            ExternalSettings.writeJson("voice.whenLocked", false)
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            // the assistant off (the default): nothing listens
            ShellState.locked = false
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            ExternalSettings.writeJson("voice.enabled", false)
            tryCompare(VoiceEngine, "wakeWordEnabled", false, within)
            turnVeraOn()
            // "Hey Vera" through the whole shell
            tryCompare(VoiceEngine, "wakeWordEnabled", true, within)
            VoiceEngine.mockWakeWord()
            tryCompare(ShellState, "voiceOpen", true, within)
            findChild(shell, "voiceOverlay").controller.close(false)
            ExternalSettings.end()
        }

        // developer.perfOverlay loads the performance overlay (slot "perf") above everything, and
        // switching it off unloads it again.
        function test_perfOverlayFollowsTheSetting() {
            verify(ExternalSettings.begin())
            const slot = findChild(shell, "slot.perf")
            verify(slot)
            verify(slot.item === null)
            verify(!findChild(shell, "perfOverlay"))
            ExternalSettings.writeJson("developer.perfOverlay", true)
            tryVerify(() => slot.item !== null, 3000 * Session.timeoutScale)
            const overlay = findChild(shell, "perfOverlay")
            verify(overlay)
            verify(!overlay.enabled)
            verify(slot.z > slotZ("touches"))
            ExternalSettings.writeJson("developer.perfOverlay", false)
            tryVerify(() => slot.item === null, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }

        // developer.showTouches (Settings > Developer > Show Touches) shows the touch ring.
        function test_showTouchesFollowsTheSetting() {
            verify(ExternalSettings.begin())
            const slot = findChild(shell, "slot.touches")
            verify(slot)
            tryVerify(() => slot.item !== null, 3000 * Session.timeoutScale)
            verify(!slot.item.visible || Session.showTouches)
            ExternalSettings.writeJson("developer.showTouches", true)
            tryVerify(() => slot.item.visible, 3000 * Session.timeoutScale)
            ExternalSettings.writeJson("developer.showTouches", false)
            tryVerify(() => Session.showTouches || !slot.item.visible, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }

        function test_allSlotsLoadedInOrder() {
            var last = -1e9
            for (var i = 0; i < expectedOrder.length; ++i) {
                var z = slotZ(expectedOrder[i])
                verify(z > last, expectedOrder[i] + " is out of z-order")
                last = z
                verify(Registry.has("slot." + expectedOrder[i]))
            }
        }

        // A stand-in for the keyboard's key area (the stock panel needs a plugin the
        // test host may lack): takes every press in the bottom 300 pt.
        Component {
            id: fakeKeys
            MouseArea {
                property int clicks: 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 300
                onClicked: clicks++
            }
        }

        function test_homeIndicatorAndSwipeStayAboveKeyboard() {
            ShellState.setupComplete = true
            ShellState.locked = false
            AppModel.launch("org.tessera.mock.music")
            verify(ShellState.appVisible)
            var keyboardSlot = findChild(shell, "slot.keyboard")
            var keys = createTemporaryObject(fakeKeys, keyboardSlot.item)
            ShellState.keyboardVisible = true
            verify(slotZ("appswitcher") > slotZ("keyboard"))
            var indicator = findChild(findChild(shell, "slot.appswitcher").item, "homeIndicator")
            verify(!indicator.visible)                     // the bar is not drawn; its strip still works
            // Keys above the edge strip still get their taps ...
            mouseClick(root, 196, 700)
            compare(keys.clicks, 1)
            // ... and a swipe from the very bottom goes home.
            mousePress(root, 196, 845)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            mouseRelease(root, 196, 695)
            verify(!ShellState.appVisible)
            compare(keys.clicks, 1)
            // Overlays that sit between the two layers keep the keyboard order.
            ShellState.ncOpen = true
            verify(slotZ("appswitcher") < slotZ("keyboard"))
            ShellState.ncOpen = false
            ShellState.keyboardVisible = false
            verify(slotZ("appswitcher") < slotZ("lockscreen"))
        }

        // ---------------------------------------------- appearance cross-fade (F-18)
        // Touch, like the phone: mouse clicks on Control Center tiles also reach the
        // home screen underneath (controlcenter issue, see docs/core-requests/shell.md).
        // A finger stays down for a few frames, as on the phone.
        // A finger tap. Like a real one it lasts at least a frame: the shell renders the
        // appearance snapshot in the first frame after the press (a slow host may take longer
        // than the 60 ms tap to draw it). Returns what the shell knew at the release.
        function touchTap(x, y) {
            var t = touchEvent(root)
            t.press(0, root, x, y)
            t.commit()
            waitForRendering(root, 2000 * Session.timeoutScale)
            wait(60)
            var presses = findChild(shell, "appearancePresses")
            var state = "released " + presses.sinceLastPress + " ms after the press (max "
                + shell.appearanceSnapshotMaxAge + "), synced since: " + presses.syncedSincePress()
            t.release(0, root, x, y)
            t.commit()
            return state
        }
        function grey(img, x, y) {
            var c = img.pixel(x, y)
            return (c.r + c.g + c.b) / 3
        }
        function test_appearanceCrossFadesFromTheTapThatFlipsIt() {
            ShellState.setupComplete = true
            ShellState.locked = false
            ShellState.darkMode = false
            ShellState.ccOpen = true
            var cc = findChild(shell, "slot.controlcenter").item
            var tile = findChild(cc, "appearanceTile")
            verify(tile)
            wait(800) // CC settles
            var fade = findChild(shell, "appearanceFade")
            var snap = findChild(shell, "appearanceSnapshot")
            verify(fade && snap)
            verify(!fade.fading)
            compare(fade.width, 0)    // idle: clipped to nothing
            var p = tile.mapToItem(root, tile.width / 2, tile.height / 2)
            var spot = { x: 196, y: 780 }
            var before = grey(grabImage(root), spot.x, spot.y)

            var tap = touchTap(p.x, p.y)
            compare(ShellState.darkMode, true)
            verify(!ShellState.appVisible)
            verify(fade.fading, "no cross-fade after the tile tap: " + tap)
            compare(fade.width, root.width)
            // Freeze the fade (grabs are slow on the software renderer) and look at
            // the snapshot alone, the new frame alone and the two half and half.
            var anim = findChild(shell, "appearanceFadeAnim")
            anim.pause()
            wait(800) // the new look settles underneath
            snap.opacity = 0
            var after = grey(grabImage(root), spot.x, spot.y)
            snap.opacity = 1
            var old = grey(grabImage(root), spot.x, spot.y)
            snap.opacity = 0.5
            var mid = grey(grabImage(root), spot.x, spot.y)
            verify(Math.abs(before - after) > 0.05, "light and dark look the same at the probe")
            verify(Math.abs(old - before) < 0.03, "snapshot is not the old frame: " + old + " vs " + before)
            verify(Math.abs(mid - (old + after) / 2) < 0.04,
                   "no blend: old " + old + " mid " + mid + " new " + after)
            anim.resume()
            // The fade advances per frame (capped), so on a slow host it takes longer.
            tryVerify(function () { return !fade.fading }, 2000 * Session.timeoutScale)

            // A switch without a fresh tap (schedule, script) is instant.
            ShellState.darkMode = false
            verify(!fade.fading)

            // Reduce Motion keeps the fade, shorter.
            ShellState.reduceMotion = true
            compare(shell.appearanceFadeMs, 150)
            tap = touchTap(p.x, p.y)
            compare(ShellState.darkMode, true)
            verify(fade.fading, "no reduced cross-fade after the tile tap: " + tap)
            tryVerify(function () { return !fade.fading }, 1000 * Session.timeoutScale)
            ShellState.ccOpen = false
        }

        // Redrawing the whole shell in the new look can take longer than the fade on a slow
        // device (QEMU: the fade was over before the test saw it). A slow frame right after
        // the flip must not eat the fade: it still runs, and over several frames.
        Component {
            id: slowFrames
            Connections {
                property int left: 0
                property int ms: 0
                target: root.Window.window
                function onAfterAnimating() {
                    if (left <= 0)
                        return
                    left--
                    const t = Date.now()
                    while (Date.now() - t < ms) {}
                }
            }
        }
        function test_appearanceFadeOutlastsASlowFrame() {
            ShellState.setupComplete = true
            ShellState.locked = false
            ShellState.darkMode = false
            ShellState.ccOpen = true
            var tile = findChild(findChild(shell, "slot.controlcenter").item, "appearanceTile")
            wait(800) // CC settles
            var fade = findChild(shell, "appearanceFade")
            var snap = findChild(shell, "appearanceSnapshot")
            var p = tile.mapToItem(root, tile.width / 2, tile.height / 2)
            var slow = createTemporaryObject(slowFrames, root)
            slow.ms = shell.appearanceFadeMs + 100
            var opacities = []
            var watch = function () { if (fade.fading) opacities.push(snap.opacity) }
            snap.opacityChanged.connect(watch)
            // The flip happens on the release; the frames after it are slower than the fade.
            var t = touchEvent(root)
            t.press(0, root, p.x, p.y)
            t.commit()
            waitForRendering(root, 2000 * Session.timeoutScale)
            wait(60)
            slow.left = 2
            t.release(0, root, p.x, p.y)
            t.commit()
            compare(ShellState.darkMode, true)
            verify(fade.fading, "the fade ended within the slow frame")
            tryVerify(function () { return !fade.fading }, 5000 * Session.timeoutScale)
            snap.opacityChanged.disconnect(watch)
            verify(opacities.length >= 5, "faded in " + opacities.length + " steps: " + JSON.stringify(opacities))
            ShellState.ccOpen = false
            ShellState.darkMode = false
        }

        function test_noSnapshotWorkOutsideLikelyFlips() {
            ShellState.setupComplete = true
            ShellState.locked = false
            AppModel.launch("org.tessera.mock.music")
            var fade = findChild(shell, "appearanceFade")
            var count = shell.snapshotAt
            mouseClick(root, 196, 400)
            compare(shell.snapshotAt, count)     // ordinary taps never render a snapshot
            ShellState.darkMode = !ShellState.darkMode
            verify(!fade.fading)
        }

        function test_backdropsWired() {
            compare(Backdrops.underlay, findChild(shell, "underlay"))
            compare(Backdrops.wallpaper, findChild(shell, "slot.wallpaper").item)
        }

        function test_launchAndGoHomeEndToEnd() {
            AppModel.launch("org.tessera.mock.music")
            verify(ShellState.appVisible)
            mousePress(root, 196, 845)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 196, 845 - i * 15)
                wait(5)
            }
            mouseRelease(root, 196, 695)
            verify(!ShellState.appVisible)
        }

        function cleanup_calls() { Telephony.resetMock() }

        function test_callSlotMountsOverlayAboveLockScreen() {
            var call = findChild(shell, "slot.call")
            verify(call && call.item, "call slot missing")
            compare(call.item.objectName, "callOverlay")
            verify(slotZ("call") > slotZ("lockscreen"))
            verify(slotZ("call") < slotZ("statusbar"))
            verify(!call.item.visible)
            compare(ShellState.callActive, false)
            ShellState.lock()
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            tryCompare(ShellState, "callActive", true)
            tryVerify(function () { return call.item.shown }, 2000)
            Telephony.hangup()
            tryCompare(ShellState, "callActive", false)
            Telephony.resetMock()
        }

        function test_homeKeyIgnoredWhileScreenOff() {
            AppModel.launch("org.tessera.mock.music")
            ShellState.screenOn = false
            HardwareKeys.click("home")
            verify(ShellState.appVisible)
            ShellState.screenOn = true
            HardwareKeys.click("home")
            verify(!ShellState.appVisible)
        }

        function test_wakeRequestReachesPower() {
            var spy = createTemporaryObject(wakeSpy, root)
            ShellState.requestWake("notification")
            compare(spy.count, 1)
            compare(spy.lastReason, "notification")
            // And power obeys: a blanked screen lights up.
            ShellState.screenOn = false
            ShellState.requestWake("test")
            tryCompare(ShellState, "screenOn", true)
        }

        function test_notificationBannerWakesLockedBlankedScreen() {
            var store = Registry.object("NotificationStore")
            verify(store, "NotificationStore not registered")
            ShellState.lock()
            ShellState.screenOn = false
            store.notify("Mail", "Hello", "body")
            tryCompare(ShellState, "screenOn", true)
            store.clear()
        }

        function test_incomingCallWakesBlankedScreen() {
            ShellState.lock()
            ShellState.screenOn = false
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            tryCompare(ShellState, "screenOn", true)
            Telephony.hangup()
            Telephony.resetMock()
        }

        function test_unlockedCallShowsBannerNotFullScreenOverlay() {
            var call = findChild(shell, "slot.call")
            var power = Registry.object("slot.power")
            verify(call && power, "slots missing")
            ShellState.locked = false
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            tryCompare(ShellState, "callActive", true)
            tryCompare(power, "useBanner", true)
            compare(call.visible, false)       // the compact banner is the only call UI
            power.bannerExpanded = true
            tryCompare(power, "useBanner", false)
            compare(call.visible, true)        // expanded: the full-screen view takes over
            power.bannerExpanded = false
            Telephony.hangup()
            tryCompare(ShellState, "callActive", false)
            Telephony.resetMock()
            compare(call.visible, true)
        }

        function test_homeKeyOnLaterPageReturnsToFirst() {
            ShellState.homePage = 2
            HardwareKeys.click("home")
            compare(ShellState.homePage, 0)
        }

        function test_nightShiftTint() {
            var tint = findChild(shell, "nightShift")
            verify(tint)
            verify(!tint.visible)
            Display.nightShift = true
            tryVerify(function () { return tint.visible && tint.opacity > 0.99 }, 2000)
            Display.nightShift = false
            tryVerify(function () { return !tint.visible }, 2000)
        }

        // ---------------------------------------------- status bar backdrop (SH-1)
        Component {
            id: paint
            Rectangle { anchors.fill: parent; z: 1000 }
        }
        function sampleNow() {
            var sampler = findChild(shell, "barSampler")
            verify(sampler, "barSampler missing")
            var n = sampler.sampleCount
            sampler.sample()
            tryVerify(function () { return sampler.sampleCount > n }, 3000)
            return sampler
        }
        // Resample until `pred(luminance)` holds (transitions of earlier steps settle first).
        function sampleUntil(pred, what) {
            var sampler = findChild(shell, "barSampler")
            for (var t = 0; t < 40; ++t) {
                sampleNow()
                if (pred(sampler.luminance))
                    return sampler
                wait(100)
            }
            verify(false, what + ": luminance " + sampler.luminance)
            return sampler
        }
        function unlockNow() {
            ShellState.setupComplete = true
            ShellState.locked = false
            var lock = findChild(shell, "slot.lockscreen").item
            tryVerify(function () { return !lock.visible }, 3000)
        }
        function statusBar() {
            var bar = findChild(shell, "slot.statusbar").item
            verify(bar, "status bar missing")
            return bar
        }

        // GPU readbacks wait for rest: nothing is grabbed while a finger is down, whatever asks.
        function test_noReadbackWhileTouchIsActive() {
            unlockNow()
            var sampler = sampleNow()
            tryVerify(function () { return ReadbackGate.idle() }, 5000)
            ReadbackGate.reset()
            const grabs = sampler.grabCount
            const done = sampler.sampleCount
            mousePress(root, 196, 400)
            sampler.request()
            sampler.sample()
            for (var i = 0; i < 15; ++i) {
                mouseMove(root, 196, 400 - i * 4)
                wait(30)
                sampler.request()
            }
            compare(sampler.grabCount, grabs, "no grab during the gesture")
            compare(ReadbackGate.readbackCount, 0)
            verify(sampler.busy, "the sample is waiting, not lost")
            mouseRelease(root, 196, 340)
            tryVerify(function () { return sampler.sampleCount > done }, 5000)
            verify(sampler.grabCount > grabs, "sampled once the shell was at rest")
            verify(ReadbackGate.readbackCount > 0)
            compare(ReadbackGate.violations, 0)
        }

        // A combination of states seen before needs no new readback.
        function test_barSamplerRemembersStates() {
            unlockNow()
            var sampler = sampleNow()
            const key0 = sampler.stateKey
            ShellState.ncOpen = true
            tryVerify(function () { return sampler.stateKey !== key0 && !sampler.busy }, 5000)
            tryVerify(function () { return ReadbackGate.idle() && !sampler.busy }, 5000)
            const grabs = sampler.grabCount
            ShellState.ncOpen = false
            tryCompare(sampler, "stateKey", key0)
            wait(150)
            compare(sampler.grabCount, grabs, "the first state is remembered")
            compare(sampler.busy, false)
        }

        // Everything that changes what sits under the bar is part of the remembered-state key (folder and
        // edit mode too, but the home screen resets them when it has no folder, so they are not driven here).
        function test_barSamplerKeyCoversWhatIsUnderTheBar() {
            unlockNow()
            var sampler = findChild(shell, "barSampler")
            var seen = {}
            function distinct(what) {
                verify(!seen[sampler.stateKey], what + ": key unchanged " + sampler.stateKey)
                seen[sampler.stateKey] = true
            }
            seen[sampler.stateKey] = true
            // The home page index leads the key (the home screen owns the writes to it).
            verify(sampler.stateKey.indexOf(String(ShellState.homePage) + ":") === 0, sampler.stateKey)
            ShellState.appLibraryOpen = true; distinct("App Library"); ShellState.appLibraryOpen = false
            ShellState.searchOpen = true; distinct("search"); ShellState.searchOpen = false
            ShellState.ncOpen = true; distinct("Notification Center"); ShellState.ncOpen = false
            ShellState.ccOpen = true; distinct("Control Center"); ShellState.ccOpen = false
            ShellState.locked = true; distinct("lock screen")
            ShellState.locked = false
            const dark = ShellState.darkMode
            ShellState.darkMode = !dark; distinct("dark mode"); ShellState.darkMode = dark
            ShellState.reset()
            seen = {}; seen[sampler.stateKey] = true
            const a = AppWindowModel.addMockWindow("org.example.one")
            AppWindowModel.activate(a)
            distinct("app in front")
            const b = AppWindowModel.addMockWindow("org.example.two")
            AppWindowModel.activate(b)
            distinct("another app in front")
        }

        function test_statusBarTurnsDarkOverLightWallpaper() {
            unlockNow()
            var wall = findChild(shell, "slot.wallpaper").item
            var white = createTemporaryObject(paint, wall, { color: "white" })
            var sampler = sampleUntil(function (l) { return l > 0.95 }, "white wallpaper")
            var bar = statusBar()
            tryCompare(bar, "lightBackdrop", true)
            compare(bar.backdropLuminance, sampler.luminance)
            // The foreground cross-fades to dark content.
            tryVerify(function () { return bar.foreground.r < 0.1 && bar.foreground.g < 0.1 }, 2000)
            white.destroy()
        }

        // Over an app at rest the bar takes the style the app gives (Kit apps report one, other
        // clients get the luminance of their top edge), whatever the wallpaper behind it.
        function test_statusBarFollowsAppStyle() {
            unlockNow()
            var wall = findChild(shell, "slot.wallpaper").item
            var black = createTemporaryObject(paint, wall, { color: "black" })
            sampleUntil(function (l) { return l < 0.02 }, "black wallpaper")
            var bar = statusBar()
            tryCompare(bar, "lightBackdrop", false)
            const dark = ShellState.darkMode
            ShellState.darkMode = false
            // A Kit app in light mode: dark content over its light background.
            AppModel.launch("org.tessera.mock.notes")
            verify(ShellState.appVisible)
            var notes = AppWindowModel.activeWindowId
            tryCompare(AppWindowModel, "activeBarStyle", "dark")
            tryCompare(bar, "lightBackdrop", true)
            // The app asks for light content (a dark header) ...
            verify(AppWindowModel.setWindowStatusBarStyle(notes, "light"))
            compare(AppWindowModel.activeBarStyle, "light")
            tryCompare(bar, "lightBackdrop", false)
            // ... and back to automatic, which follows the appearance.
            verify(AppWindowModel.setWindowStatusBarStyle(notes, ""))
            tryCompare(bar, "lightBackdrop", true)
            ShellState.darkMode = true
            tryCompare(AppWindowModel, "activeBarStyle", "light")
            tryCompare(bar, "lightBackdrop", false)
            ShellState.darkMode = false
            // Another client: the luminance of its sampled top edge.
            AppModel.launch("org.tessera.mock.maps")
            var maps = AppWindowModel.activeWindowId
            verify(maps !== notes)
            AppWindowModel.setTopColor(maps, "#fafafa")
            tryCompare(bar, "lightBackdrop", true)
            AppWindowModel.setTopColor(maps, "#123040")
            tryCompare(bar, "lightBackdrop", false)
            tryVerify(function() { return shell.appUnderBar }, 3000 * Session.timeoutScale, "app at rest under the bar")
            // A shell overlay over the app: the bar samples what is behind it again.
            ShellState.ccOpen = true
            tryVerify(function() { return !shell.appUnderBar }, 3000 * Session.timeoutScale)
            sampleNow()
            compare(bar.lightBackdrop, shell.sampledLight)
            ShellState.ccOpen = false
            tryVerify(function() { return shell.appUnderBar }, 3000 * Session.timeoutScale, "app at rest under the bar")
            // Home: the wallpaper again.
            ShellState.goHome()
            tryVerify(function() { return !shell.appUnderBar }, 3000 * Session.timeoutScale)
            sampleUntil(function (l) { return l < 0.02 }, "black wallpaper at home")
            tryCompare(bar, "lightBackdrop", false)
            compare(AppWindowModel.activeBarStyle, "")
            ShellState.darkMode = dark
            black.destroy()
        }

        function test_statusBarLuminanceHysteresis() {
            unlockNow()
            var wall = findChild(shell, "slot.wallpaper").item
            var bar = statusBar()
            var cover = createTemporaryObject(paint, wall, { color: "black" })
            sampleUntil(function (l) { return l < 0.02 }, "black wallpaper")
            tryCompare(bar, "lightBackdrop", false)
            // 0.55 is between the thresholds: stays light content coming from dark ...
            cover.color = Qt.rgba(0.55, 0.55, 0.55, 1)
            var sampler = sampleNow()
            fuzzyCompare(sampler.luminance, 0.55, 0.02)
            compare(bar.lightBackdrop, false)
            // ... flips above 0.62 ...
            cover.color = Qt.rgba(0.7, 0.7, 0.7, 1)
            sampleNow()
            compare(bar.lightBackdrop, true)
            // ... and holds dark content at 0.55 coming from light.
            cover.color = Qt.rgba(0.55, 0.55, 0.55, 1)
            sampleNow()
            compare(bar.lightBackdrop, true)
            cover.color = Qt.rgba(0.4, 0.4, 0.4, 1)
            sampleNow()
            compare(bar.lightBackdrop, false)
        }

        function test_lockScreenScrimCountsBehindTheBar() {
            // On the lock screen the lock layer (wallpaper + scrim) is what is sampled,
            // not the home wallpaper underneath.
            var wall = findChild(shell, "slot.wallpaper").item
            var white = createTemporaryObject(paint, wall, { color: "white" })
            unlockNow()
            sampleUntil(function (l) { return l > 0.95 }, "white wallpaper")
            ShellState.lock()
            sampleUntil(function (l) { return l < 0.9 }, "lock layer")
            white.destroy()
        }

        function test_statusBarTapScrollsNotificationCenterToTop() {
            unlockNow()
            var store = Registry.object("NotificationStore")
            for (var i = 0; i < 14; ++i)
                store.notify("App " + i, "Title " + i, "A body line that takes some room " + i, "", "org.example.app" + i)
            ShellState.ncOpen = true
            var nc = findChild(shell, "slot.notificationcenter").item
            var list = findChild(nc, "notificationList")
            verify(list)
            tryVerify(function () { return list.contentHeight > list.height + 200 }, 3000)
            list.contentY = list.originY + 200
            verify(list.contentY > list.originY + 150)
            // A tap on the bar (outside any pill) scrolls the list back with a spring.
            mouseClick(root, 120, 14)
            tryVerify(function () { return Math.abs(list.contentY - list.originY + list.topMargin) < 1 }, 3000)
            ShellState.ncOpen = false
            store.clear()
        }

        function test_statusBarTapWithNothingToScroll() {
            unlockNow()
            compare(shell.scrollToTop(), null)
        }

        // ---------------------------------------------- SMS while Messages is closed (S-3)
        SignalSpy { id: smsPosted; signalName: "posted" }
        SignalSpy { id: smsOpen; signalName: "openRequested" }

        function test_smsWhileMessagesClosedNotifies() {
            var sms = findChild(shell, "smsNotifier")
            verify(sms, "smsNotifier missing")
            var store = Registry.object("NotificationStore")
            store.clear()
            smsPosted.target = sms
            smsPosted.clear()
            verify(Telephony.simulateSms("+1 555 0100", "Running late"))
            tryCompare(smsPosted, "count", 1)
            var id = smsPosted.signalArguments[0][0]
            compare(smsPosted.signalArguments[0][1], "+15550100")
            var n = store.get(id)
            compare(n.summary, "+1 555 0100")      // no address book in mock mode: the number
            compare(n.body, "Running late")
            compare(n.appId, "org.tessera.Messages")
            compare(n.category, "im.received")
            var hints = sms.hintsFor(id)
            compare(hints["desktop-entry"], "org.tessera.Messages")
            compare(hints["x-tessera-conversation"], "+15550100")
            compare(hints["category"], "im.received")
            // A newer text in the same conversation replaces the card.
            var before = store.count
            verify(Telephony.simulateSms("+15550100", "Now really late"))
            tryCompare(smsPosted, "count", 2)
            compare(smsPosted.signalArguments[1][0], id)
            compare(store.count, before)
            compare(store.get(id).body, "Now really late")
            // Another sender gets its own card.
            verify(Telephony.simulateSms("+1 555 0199", "Hello"))
            tryCompare(smsPosted, "count", 3)
            verify(smsPosted.signalArguments[2][0] !== id)
            compare(store.count, before + 1)
            store.clear()
            Telephony.resetMock()
        }

        function test_smsTapOpensTheConversation() {
            var sms = findChild(shell, "smsNotifier")
            var store = Registry.object("NotificationStore")
            store.clear()
            smsPosted.target = sms
            smsPosted.clear()
            smsOpen.target = sms
            smsOpen.clear()
            verify(Telephony.simulateSms("+44 20 7946 0000", "Tap me"))
            tryCompare(smsPosted, "count", 1)
            var id = smsPosted.signalArguments[0][0]
            // What a tap on the card does (NotificationActions.open -> activate).
            store.activate(id)
            compare(smsOpen.count, 1)
            compare(smsOpen.signalArguments[0][0], "org.tessera.Messages")
            compare(smsOpen.signalArguments[0][1], "+442079460000")
            compare(store.get(id).id, undefined)    // the card is gone
            compare(sms.conversationFor(id), "")
            store.clear()
            Telephony.resetMock()
        }

        function test_smsWhileMessagesRunsIsLeftToTheApp() {
            var sms = findChild(shell, "smsNotifier")
            var store = Registry.object("NotificationStore")
            store.clear()
            smsPosted.target = sms
            smsPosted.clear()
            AppWindowModel.addMockWindow("org.tessera.Messages", "Messages")
            verify(sms.appRunning())
            verify(Telephony.simulateSms("+1 555 0100", "Hi"))
            wait(50)
            compare(smsPosted.count, 0)
            compare(store.count, 0)
            Telephony.resetMock()
        }

        function test_homeKey() {
            AppModel.launch("org.tessera.mock.music")
            HardwareKeys.click("home")
            verify(!ShellState.appVisible)
        }
    }
}
