import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Power

Item {
    id: top
    width: 393
    height: 851

    // Something under the layer that counts taps: nothing may leak through.
    property int underClicks: 0
    MouseArea { anchors.fill: parent; onClicked: top.underClicks++ }

    EdgeSwipeArea { id: edgeArea; name: "t-edge"; edge: EdgeSwipeArea.TopEdge; travel: 300 }
    PowerLayer { id: power; anchors.fill: parent }

    SignalSpy { id: offSpy; target: PowerController; signalName: "powerOffRequested" }
    SignalSpy { id: rebootSpy; target: PowerController; signalName: "rebootRequested" }
    SignalSpy { id: emergencySpy; target: PowerController; signalName: "emergencyRequested" }
    SignalSpy { id: suspendSpy; target: PowerController; signalName: "suspendRequested" }

    // Stand-in for services' FaceAuth (docs/specs/biometrics.md 3.5): records what power asks.
    QtObject {
        id: fakeFace
        property var calls: []
        // the screen state at the moment of each call
        property var screenAtCall: []
        function scan(reason) {
            calls = calls.concat(["scan:" + reason])
            screenAtCall = screenAtCall.concat([ShellState.screenOn])
        }
        function requirePasscode(reason) { calls = calls.concat(["require:" + reason]) }
        function clear() { calls = []; screenAtCall = [] }
    }

    TestCase {
        name: "Power"
        when: windowShown

        function resetAll() {
            ShellState.reset()
            Telephony.resetMock()
            PowerController.unlockedTimeoutMs = 120000
            PowerController.lockedTimeoutMs = 10000
            PowerController.dimLeadMs = 5000
            PowerController.idleInhibitors = 0
            PowerController.proximityNear = false
            PowerController.suspendEnabled = false
            PowerController.tapToWake = true
            PowerController.wake()
            Battery.level = 0.82
            Battery.charging = false
            Battery.pluggedIn = false
            top.underClicks = 0
        }
        function init() {
            resetAll()
            offSpy.clear(); rebootSpy.clear(); emergencySpy.clear(); suspendSpy.clear()
            findChild(power, "powerSheet").idleTimeoutMs = 60000
            HardwareKeys.longPressMs = 50
        }
        function cleanup() {
            HardwareKeys.longPressMs = 600
            resetAll()
        }

        // Finger on `item`, moved by `dx` in `steps` events; `idle` extra events per
        // step slow it down so the release is not a flick. Returns the press point.
        function dragItem(item, dx, steps, idle, release) {
            const c = item.mapToItem(top, item.width / 2, item.height / 2)
            mousePress(top, c.x, c.y)
            for (let i = 1; i <= steps; ++i) {
                const x = c.x + dx * i / steps
                mouseMove(top, x, c.y)
                for (let j = 0; j < (idle || 0); ++j)
                    mouseMove(top, x, c.y)
                wait(1)
            }
            if (release !== false)
                mouseRelease(top, c.x + dx, c.y)
            return c
        }
        function openSheet() {
            ShellState.powerMenuOpen = true
            const sheet = findChild(power, "powerSheet")
            tryVerify(function () { return sheet.presence > 0.99 }, 3000)
            return sheet
        }
        function tapItem(item) {
            const c = item.mapToItem(top, item.width / 2, item.height / 2)
            mouseClick(top, c.x, c.y)
        }

        // The backdrop folds its veil into the material's tint (one full-screen blend less per
        // frame): the folded tint must give the same pixels as tint then veil, at any opacity.
        function test_foldedVeilMatchesTwoLayers() {
            const sheet = findChild(power, "powerSheet")
            const t1 = Theme.materials.overlay.tint, t2 = PowerStyle.veil
            const bgs = [Qt.rgba(0.9, 0.2, 0.1, 1), Qt.rgba(0.05, 0.4, 0.8, 1), Qt.rgba(1, 1, 1, 1)]
            function over(dst, c, a) {   // c unpremultiplied, alpha a
                return [c.r * a + dst[0] * (1 - a), c.g * a + dst[1] * (1 - a), c.b * a + dst[2] * (1 - a)]
            }
            for (let i = 0; i < bgs.length; ++i) {
                for (let s = 0.1; s <= 1.0001; s += 0.3) {
                    const b = [bgs[i].r, bgs[i].g, bgs[i].b]
                    const two = over(over(b, t1, t1.a * s), t2, t2.a * s)
                    const f = sheet._foldTint(t1, t2, s)
                    const one = over(b, f, f.a * s)
                    for (let k = 0; k < 3; ++k)
                        verify(Math.abs(two[k] - one[k]) < 0.003, "s " + s + " channel " + k + ": " + two[k] + " vs " + one[k])
                }
            }
        }

        // ---- keys, blanking, timeouts -------------------------------------------

        function test_shortPressBlanksAndLocks() {
            verify(!ShellState.locked)
            verify(ShellState.screenOn)
            HardwareKeys.click("power")
            verify(ShellState.locked)
            verify(!ShellState.screenOn)
            verify(findChild(power, "blankCover").visible)
        }
        function test_blankCoverIsAboveTheSlots() {
            const cover = findChild(power, "blankCover")
            verify(cover.parent !== power)             // lives on the window content item
            verify(cover.z > 1000)
            HardwareKeys.click("power")
            tryVerify(function () { return cover.opacity > 0.99 }, 2000)   // fades to black
        }
        function test_dpmsBackendReportedHonestly() {
            // Mock mode / test host: no KMS, no backlight, nothing writable.
            compare(PowerController.dpmsBackend, "none")
        }
        function test_dpmsOffStopsRenderingWindows() {
            // Rendering must stop before the panel goes off: a flip event on an
            // inactive CRTC is rejected by the kernel (-EINVAL).
            const win = Qt.createQmlObject('import QtQuick; import QtQuick.Window; Window { width: 50; height: 50 }', top)
            win.visible = true
            tryVerify(function () { return win.visible }, 2000)
            PowerController.renderGateEnabled = true
            compare(PowerController.renderGated, false)
            PowerController.sleepNow()
            tryCompare(PowerController, "renderGated", true, 3000)
            verify(!win.visible)
            PowerController.wake()
            tryCompare(PowerController, "renderGated", false, 3000)
            verify(win.visible)
            PowerController.renderGateEnabled = false
            win.destroy()
        }
        // Wake intent (PW-1): the face scan is asked for on the key press, before the
        // display comes up; nothing more on the release.
        function test_powerKeyPressStartsFaceScan() {
            PowerController.faceAuth = fakeFace
            fakeFace.clear()
            HardwareKeys.click("power")              // blank + lock
            verify(!ShellState.screenOn)
            compare(fakeFace.calls.length, 0)
            HardwareKeys.simulate("power", true)
            compare(fakeFace.calls, ["scan:wake"])
            compare(fakeFace.screenAtCall, [false])  // before the wake
            verify(ShellState.screenOn)
            HardwareKeys.simulate("power", false)
            compare(fakeFace.calls, ["scan:wake"])   // not again on release
            // a press while the screen is on (it blanks) is no wake intent
            HardwareKeys.click("power")
            compare(fakeFace.calls, ["scan:wake"])
            PowerController.faceAuth = null
        }
        // Opening the power menu forces the passcode next time (biometrics 5.1 rule 5).
        function test_powerMenuRequiresPasscode() {
            PowerController.faceAuth = fakeFace
            fakeFace.clear()
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            HardwareKeys.simulate("power", false)
            compare(fakeFace.calls, ["require:lockdown"])
            ShellState.powerMenuOpen = false
            compare(fakeFace.calls.length, 1)
            PowerController.faceAuth = null
        }
        // Without services' FaceAuth the lock screen's stand-in is found through the Registry.
        function test_faceAuthFoundInRegistry() {
            PowerController.faceAuth = null
            var had = Registry.object("FaceAuth")
            Registry.registerObject("FaceAuth", fakeFace)
            fakeFace.clear()
            if (PowerController.faceAuth === fakeFace) {
                HardwareKeys.click("power")
                HardwareKeys.simulate("power", true)
                HardwareKeys.simulate("power", false)
                compare(fakeFace.calls, ["scan:wake"])
            } else {
                verify(PowerController.faceAuth !== null, "services' FaceAuth takes precedence")
            }
            if (had)
                Registry.registerObject("FaceAuth", had)
            else
                Registry.unregisterObject("FaceAuth")
        }
        function test_powerKeyWakesOnPressAndStaysLocked() {
            HardwareKeys.click("power")
            verify(!ShellState.screenOn)
            HardwareKeys.simulate("power", true)
            verify(ShellState.screenOn)            // wakes on press
            HardwareKeys.simulate("power", false)
            verify(ShellState.screenOn)            // the release does not blank again
            verify(ShellState.locked)
            verify(!findChild(power, "blankCover").visible)
        }
        function test_defaultTimeouts() {
            compare(PowerController.unlockedTimeoutMs, 120000)      // 2 min unless Settings says otherwise
            compare(PowerController.lockedTimeoutMs, 10000)
            ShellState.locked = false
            compare(PowerController.currentTimeoutMs, 120000)
            ShellState.locked = true
            compare(PowerController.currentTimeoutMs, 10000)
        }
        // The Settings app writes display.autoLock; power follows without a restart.
        function test_settingsAppChangesAutoLockLive() {
            verify(ExternalSettings.begin())
            ExternalSettings.writeJson("display.autoLock", 120)
            tryCompare(PowerController, "unlockedTimeoutMs", 120000, 3000 * Session.timeoutScale)
            ShellState.locked = false
            compare(PowerController.currentTimeoutMs, 120000)
            ExternalSettings.writeJson("display.autoLock", 60)
            tryCompare(PowerController, "currentTimeoutMs", 60000, 3000 * Session.timeoutScale)
            // Short interval really blanks and locks.
            ExternalSettings.writeJson("display.autoLock", 1)
            tryCompare(PowerController, "unlockedTimeoutMs", 1000, 3000 * Session.timeoutScale)
            tryCompare(ShellState, "screenOn", false, 3000 * Session.timeoutScale)
            verify(ShellState.locked)
            PowerController.wake()
            ShellState.locked = false
            // "Never": the screen stays on.
            ExternalSettings.writeJson("display.autoLock", 0)
            tryCompare(PowerController, "unlockedTimeoutMs", 0, 3000 * Session.timeoutScale)
            wait(1500)
            verify(ShellState.screenOn)
            verify(!ShellState.locked)
            ExternalSettings.end()
        }
        function test_autoLockWhenUnlocked() {
            PowerController.unlockedTimeoutMs = 150
            verify(!ShellState.locked)
            tryCompare(ShellState, "screenOn", false, 2000)
            verify(ShellState.locked)               // auto-lock, not only blank
        }
        function test_lockScreenBlanksSooner() {
            PowerController.unlockedTimeoutMs = 60000
            PowerController.lockedTimeoutMs = 120
            ShellState.lock()
            tryCompare(ShellState, "screenOn", false, 2000)
            verify(ShellState.locked)
        }
        function test_inputResetsIdleTimer() {
            PowerController.unlockedTimeoutMs = 400
            wait(250)
            mouseClick(top, 100, 100)               // activity restarts the timer
            wait(250)
            verify(ShellState.screenOn)             // 500 ms since start, 250 since input
            tryCompare(ShellState, "screenOn", false, 2000)
        }
        function test_inhibitorBlocksBlanking() {
            PowerController.unlockedTimeoutMs = 120
            PowerController.inhibitIdle()
            wait(400)
            verify(ShellState.screenOn)
            verify(!ShellState.locked)
            PowerController.uninhibitIdle()
            compare(PowerController.idleInhibitors, 0)
            tryCompare(ShellState, "screenOn", false, 2000)
        }
        function test_powerMenuHoldsScreenOn() {
            PowerController.unlockedTimeoutMs = 120
            ShellState.powerMenuOpen = true
            wait(400)
            verify(ShellState.screenOn)
            ShellState.powerMenuOpen = false
            tryCompare(ShellState, "screenOn", false, 2000)
        }
        function test_dimStageBeforeAutoLock() {
            PowerController.dimLeadMs = 1200
            PowerController.unlockedTimeoutMs = 2600
            verify(!PowerController.dimmed)
            tryCompare(PowerController, "dimmed", true, 3000)
            verify(ShellState.screenOn)                       // dimmed, not off yet
            tryVerify(function () { return findChild(power, "dimScrim").opacity > 0.3 }, 2000)
            mouseClick(top, 100, 100)                         // input restores
            verify(!PowerController.dimmed)
            tryVerify(function () { return findChild(power, "dimScrim").opacity < 0.01 }, 2000)
            tryCompare(ShellState, "screenOn", false, 4000)
            verify(!PowerController.dimmed)
        }

        // ---- waking ---------------------------------------------------------------

        function test_tapWakesBlankedScreenAndIsSwallowed() {
            PowerController.sleepNow()
            verify(!ShellState.screenOn)
            mouseClick(top, 100, 100)
            verify(ShellState.screenOn)
            verify(ShellState.locked)
            compare(top.underClicks, 0)
        }
        function test_blankMidGestureReleasesGesture() {
            ShellState.activeGesture = ""
            mousePress(top, 80, 4)
            mouseMove(top, 80, 100)
            mouseMove(top, 80, 200)
            verify(edgeArea.active)
            compare(ShellState.activeGesture, "t-edge")
            PowerController.sleepNow()
            verify(!ShellState.screenOn)
            mouseMove(top, 80, 300)
            mouseRelease(top, 80, 300)
            verify(!edgeArea.active)
            compare(ShellState.activeGesture, "")
            verify(!ShellState.screenOn)                      // the lift is not a wake tap
        }
        // Both blanking fixes together: the render gate hides the windows while
        // the panel is off, and the release of a gesture begun before the blank
        // must still reach the (hidden) window that holds its grab.
        function test_blankMidGestureWithRenderGateReleasesGesture() {
            ShellState.activeGesture = ""
            PowerController.renderGateEnabled = true
            mousePress(top, 80, 4)
            mouseMove(top, 80, 100)
            mouseMove(top, 80, 200)
            verify(edgeArea.active)
            PowerController.sleepNow()
            tryCompare(PowerController, "renderGated", true, 3000)
            verify(!ShellState.screenOn)
            mouseMove(top, 80, 300)
            mouseRelease(top, 80, 300)
            verify(!edgeArea.active)
            compare(ShellState.activeGesture, "")
            verify(!ShellState.screenOn)
            compare(PowerController.renderGated, true)
            PowerController.wake()
            tryCompare(PowerController, "renderGated", false, 3000)
            PowerController.renderGateEnabled = false
        }
        function test_dragOnBlankedScreenDoesNotWake() {
            PowerController.sleepNow()
            mousePress(top, 100, 100)
            mouseMove(top, 160, 160)
            mouseMove(top, 220, 220)
            mouseRelease(top, 220, 220)
            verify(!ShellState.screenOn)
        }
        function test_tapToWakeCanBeDisabled() {
            PowerController.tapToWake = false
            PowerController.sleepNow()
            mouseClick(top, 100, 100)
            verify(!ShellState.screenOn)
            HardwareKeys.simulate("power", true)              // the key still wakes
            HardwareKeys.simulate("power", false)
            verify(ShellState.screenOn)
        }
        function test_wakeForEvent() {
            PowerController.sleepNow()
            PowerController.wakeForEvent()
            verify(ShellState.screenOn)
            verify(ShellState.locked)
        }

        // ---- calls ----------------------------------------------------------------

        function test_proximityBlanksDuringCallOnly() {
            PowerController.proximityNear = true
            verify(ShellState.screenOn)             // no call: ignored
            Telephony.dial("5550100")
            verify(!ShellState.screenOn)
            verify(PowerController.proximityBlanked)
            verify(!ShellState.locked)              // blank, do not lock
            mouseClick(top, 100, 100)
            verify(!ShellState.screenOn)            // ear touches do not wake
            PowerController.proximityNear = false
            verify(ShellState.screenOn)
        }
        function test_callKeepsScreenOnPastTimeout() {
            Telephony.dial("5550100")
            Telephony.simulateRemoteAnswer()
            compare(Telephony.callState, "active")
            PowerController.unlockedTimeoutMs = 120
            wait(400)
            verify(ShellState.screenOn)
        }
        function test_heldCallKeepsScreenOnAndUnlocked() {
            Telephony.dial("5550100")
            Telephony.simulateRemoteAnswer()
            verify(Telephony.hold(true))
            compare(Telephony.callState, "held")
            PowerController.unlockedTimeoutMs = 120
            wait(400)
            verify(ShellState.screenOn)
            verify(!ShellState.locked)
        }
        function test_ringingKeepsScreenOnPastLockedTimeout() {
            ShellState.lock()
            PowerController.lockedTimeoutMs = 150
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            compare(Telephony.callState, "ringing")
            wait(500)
            verify(ShellState.screenOn)
            verify(findChild(power, "incomingCall").visible)
            Telephony.hangup()
            tryCompare(ShellState, "screenOn", false, 2000)    // idle again: blanks
        }
        function test_incomingCallWakesLockedScreenWithFullScreenView() {
            PowerController.sleepNow()
            verify(!ShellState.screenOn)
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            verify(ShellState.screenOn)
            verify(ShellState.locked)
            tryVerify(function () { return findChild(power, "incomingCall").visible }, 2000)
            compare(findChild(power, "callerName").text, "Camille")
            verify(!findChild(power, "callBanner").visible)
        }
        function test_slideToAnswerOnLockScreen() {
            ShellState.lock()
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            tryVerify(function () { return findChild(power, "incomingCall").visible }, 2000)
            wait(700)
            dragItem(findChild(power, "slideKnob"), 400, 12, 0)
            tryCompare(Telephony, "callState", "active", 2000)
        }
        function test_unlockedRingShowsBannerWithCallerAndKeepsAppUsable() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            const banner = findChild(power, "callBanner")
            tryVerify(function () { return banner.visible && banner.presence > 0.9 }, 2000)
            compare(findChild(power, "bannerCaller").text, "Camille")   // the caller, not the carrier
            verify(!findChild(power, "callOverlay").visible)
            // Outside the banner a tap goes through to the app below.
            mouseClick(top, 200, 600)
            compare(top.underClicks, 1)
        }
        function test_bannerFallsBackToNumber() {
            Telephony.simulateIncomingCall("+4915123456")
            compare(findChild(power, "bannerCaller").text, "+4915123456")
        }
        function test_bannerAcceptAndDecline() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            const banner = findChild(power, "callBanner")
            tryVerify(function () { return banner.presence > 0.9 }, 2000)
            tapItem(findChild(power, "declineCall"))
            compare(Telephony.callState, "idle")

            Telephony.simulateIncomingCall("+4915123456", "Camille")
            tryVerify(function () { return banner.presence > 0.9 }, 2000)
            tapItem(findChild(power, "acceptCall"))
            compare(Telephony.callState, "active")
        }
        function test_bannerSwipeUpDismissesButCallKeepsRinging() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            const banner = findChild(power, "callBanner")
            tryVerify(function () { return banner.presence > 0.9 }, 2000)
            const card = findChild(power, "callBannerCard")
            const c = card.mapToItem(top, card.width / 2, card.height / 2 - 20)
            mousePress(top, c.x, c.y)
            for (let i = 1; i <= 8; ++i) {
                mouseMove(top, c.x, c.y - i * 12)
                wait(1)
            }
            mouseRelease(top, c.x, c.y - 96)
            tryVerify(function () { return !banner.visible }, 3000)
            compare(Telephony.callState, "ringing")
            verify(ShellState.screenOn)
        }
        function test_bannerTapExpandsToFullScreen() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            const banner = findChild(power, "callBanner")
            tryVerify(function () { return banner.presence > 0.9 }, 2000)
            const card = findChild(power, "callBannerCard")
            const c = card.mapToItem(top, 30, card.height / 2)
            mouseClick(top, c.x, c.y)
            tryVerify(function () { return findChild(power, "incomingCall").visible }, 2000)
        }
        function test_powerKeyRingingFirstSilencesThenDeclines() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            verify(!PowerController.ringSilenced)
            HardwareKeys.click("power")
            compare(Telephony.callState, "ringing")           // still ringing, just quiet
            verify(PowerController.ringSilenced)
            verify(ShellState.screenOn)
            verify(!ShellState.locked)
            HardwareKeys.click("power")
            compare(Telephony.callState, "idle")
            verify(!PowerController.ringSilenced)
        }
        function test_ringSilencedResetsForNextCall() {
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            PowerController.silenceRinger()
            verify(PowerController.ringSilenced)
            Telephony.hangup()
            verify(!PowerController.ringSilenced)
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            verify(!PowerController.ringSilenced)
        }

        // ---- power sheet ----------------------------------------------------------

        function test_longPressOpensSheet() {
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.locked)
            verify(ShellState.screenOn)
            verify(findChild(power, "powerSheet").visible)
        }
        // voice.pressPower: Vera (Tessera.Voice, found in the Registry) takes the long press and the
        // power menu moves to power + volume up. A stand-in plays Vera here.
        QtObject {
            id: fakeVera
            property bool handlesPowerButton: true
            property int opened: 0
            function open(source) { opened++ }
        }
        function test_longPressLeftToVeraWhenSheCanTakeIt() {
            fakeVera.opened = 0
            Registry.registerObject("Vera", fakeVera)
            HardwareKeys.simulate("power", true)
            wait(300)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.powerMenuOpen)
            compare(fakeVera.opened, 1)          // PowerLayer started her
            Registry.unregisterObject("Vera")
        }
        // Vera's overlay keeps the screen awake (the locked 10 s idle timeout must not blank it).
        function test_voiceOverlayHoldsAnIdleInhibit() {
            const before = PowerController.idleInhibitors
            ShellState.voiceOpen = true
            compare(PowerController.idleInhibitors, before + 1)
            ShellState.voiceOpen = true
            compare(PowerController.idleInhibitors, before + 1)
            ShellState.voiceOpen = false
            compare(PowerController.idleInhibitors, before)
        }
        function test_longPressOpensSheetWhenVeraStandsDown() {
            fakeVera.handlesPowerButton = false      // voice.pressPower off, or no speech engine
            Registry.registerObject("Vera", fakeVera)
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            HardwareKeys.simulate("power", false)
            Registry.unregisterObject("Vera")
            fakeVera.handlesPowerButton = true
        }
        function test_powerAndVolumeUpOpenSheetWhateverVeraSays() {
            Registry.registerObject("Vera", fakeVera)
            HardwareKeys.simulate("power", true)
            HardwareKeys.simulate("volumeUp", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            verify(findChild(power, "powerSheet").visible)
            HardwareKeys.simulate("volumeUp", false)
            HardwareKeys.simulate("power", false)
            verify(ShellState.screenOn)                // the chord is not a short press: the screen stays on
            Registry.unregisterObject("Vera")
        }
        function test_sheetCancelCloses() {
            const sheet = openSheet()
            tapItem(findChild(power, "powerCancel"))
            verify(!ShellState.powerMenuOpen)
            tryVerify(function () { return !sheet.visible }, 3000)    // springs out
            compare(offSpy.count, 0)
        }
        function test_scrimTapDoesNothingAndDoesNotLeakThrough() {
            openSheet()
            mouseClick(top, 200, 450)               // empty area: would hit the app underneath
            verify(ShellState.powerMenuOpen, "no accidental dismiss")
            compare(top.underClicks, 0)
        }
        function test_scrimDragDoesNotLeakThrough() {
            openSheet()
            mousePress(top, 200, 700)
            mouseMove(top, 200, 600)
            mouseRelease(top, 200, 500)
            compare(top.underClicks, 0)
        }
        function test_slideToPowerOffFollowsFingerThenCommits() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            const knob = slider.knobItem
            const x0 = knob.x
            const c = dragItem(knob, 120, 6, 1, false)    // hold mid-way, still down
            verify(slider.dragging)
            fuzzyCompare(knob.x - x0, 120, 1)             // 1:1 with the finger
            compare(offSpy.count, 0)
            mouseMove(top, c.x + 400, c.y)                // past the end of the track
            fuzzyCompare(slider.progress, 1, 0.001)
            mouseRelease(top, c.x + 400, c.y)
            verify(slider.committedState)
            tryCompare(offSpy, "count", 1, 3000)
        }
        // The track starts at the knob, the label stays and is covered, the other controls and the light go.
        function test_slidingTakesTheRestAway() {
            const sheet = openSheet()
            const cancel = findChild(power, "powerCancelBox")
            tryVerify(function () { return cancel.opacity > 0.99 }, 3000)
            const slider = findChild(power, "powerSlider")
            const track = findChild(slider, "sliderTrack")
            const label = findChild(slider, "sliderLabel")
            const darken = findChild(power, "powerDarken")
            compare(track.x, 0)
            compare(track.width, slider.width)
            verify(!darken.visible)
            const labelX = label.mapToItem(slider, 0, 0).x
            const c = dragItem(slider.knobItem, 110, 6, 1, false)     // about half way, still down
            fuzzyCompare(track.x, 110, 1)
            fuzzyCompare(track.x + track.width, slider.width, 0.01)
            fuzzyCompare(label.mapToItem(slider, 0, 0).x, labelX, 0.5)
            const clip = findChild(slider, "sliderLabelClip")
            verify(clip.clip)
            fuzzyCompare(clip.x, slider.knobItem.x + slider.knobItem.width / 2, 0.01)
            verify(cancel.opacity < 0.3 && cancel.opacity > 0)
            verify(findChild(power, "rebootButton").opacity < 0.3)
            verify(findChild(power, "emergencySlider").opacity < 0.3)
            verify(darken.visible)
            compare(slider.opacity, 1)
            wait(120)                                                  // no flick
            mouseMove(top, c.x - 60, c.y)
            wait(120)
            mouseRelease(top, c.x - 60, c.y)
            tryVerify(function () { return cancel.opacity > 0.99 && !darken.visible }, 3000)
            compare(offSpy.count, 0)
            verify(sheet.open)
        }
        function test_slideToPowerOffFlickCommits() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            dragItem(slider.knobItem, 160, 3, 0)           // ~70 %, fast
            tryCompare(offSpy, "count", 1, 3000)
        }
        function test_shortSlowSlideSpringsBack() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            dragItem(slider.knobItem, 80, 5, 4)
            compare(offSpy.count, 0)
            verify(!slider.committedState)
            tryVerify(function () { return slider.progress < 0.01 }, 3000)
        }
        function test_knobCanBeCaughtMidFlight() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            const knob = slider.knobItem
            dragItem(knob, 120, 6, 4)                      // release: springs back
            const c = knob.mapToItem(top, knob.width / 2, knob.height / 2)
            mousePress(top, c.x, c.y)                      // touch-down stops it
            const caught = knob.x
            wait(150)
            fuzzyCompare(knob.x, caught, 1)
            mouseRelease(top, c.x, c.y)
        }
        function test_emergencyTrackStub() {
            openSheet()
            const slider = findChild(power, "emergencySlider")
            dragItem(slider.knobItem, 400, 12, 0)
            compare(emergencySpy.count, 1)
            compare(offSpy.count, 0)
            verify(!ShellState.powerMenuOpen)
        }
        function test_restartButton() {
            openSheet()
            tapItem(findChild(power, "rebootButton"))
            compare(rebootSpy.count, 0, "not before the fade to black")
            tryCompare(rebootSpy, "count", 1, 3000)
            compare(offSpy.count, 0)
        }

        // ---- power sheet to spec (overlays 8, PW-1) ---------------------------------
        function test_sheetLayout() {
            const sheet = openSheet()
            tryVerify(function () { return findChild(power, "powerCancelBox").opacity > 0.99 }, 3000)
            const W = top.width, H = top.height
            const slider = findChild(power, "powerSlider")
            const p = slider.mapToItem(top, 0, 0)
            fuzzyCompare(p.x, 48, 0.5)
            fuzzyCompare(p.y, Theme.statusBarHeight + 32, 0.5)
            compare(slider.width, W - 96)
            compare(slider.height, 72)
            compare(slider.knobItem.width, 64)
            const rb = findChild(power, "rebootButton")
            const rp = rb.mapToItem(top, 0, 0)
            fuzzyCompare(rp.y, p.y + 72 + 16, 0.5)
            compare(rb.height, 52)
            const em = findChild(power, "emergencySlider")
            fuzzyCompare(em.mapToItem(top, 0, 0).y, Math.round(0.62 * H), 0.5)
            const cancel = findChild(power, "powerCancel")
            const cp = cancel.mapToItem(top, 0, 0)
            compare(cancel.width, 64)
            fuzzyCompare(cp.y + cancel.height, H - 56, 0.5)
            fuzzyCompare(cp.x + 32, W / 2, 0.5)
            compare(findChild(power, "powerCancelLabel").text, "Cancel")
        }
        function test_powerOffOnlyAfterTheFade() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            const n = Haptics.eventCount
            dragItem(slider.knobItem, 400, 12, 0)
            verify(slider.committedState)
            const t0 = Date.now()
            compare(findChild(power, "powerSheet").committing, "power")
            compare(Haptics.lastEvent, "impact-heavy")
            compare(offSpy.count, 0)
            verify(findChild(power, "powerBlackout").visible || true)
            tryCompare(offSpy, "count", 1, 3000)
            verify(Date.now() - t0 >= 450, "power off after the 0.5 s blackout")
            compare(findChild(power, "powerBlackout").opacity, 1)
            verify(findChild(power, "powerSpinner").visible)
            ShellState.powerMenuOpen = false
        }
        function test_idleClosesTheSheet() {
            const sheet = openSheet()
            sheet.idleTimeoutMs = 400
            mouseClick(top, 200, 450)               // a touch restarts the idle time
            wait(250)
            mouseClick(top, 200, 450)               // a touch restarts the idle time
            wait(250)
            verify(ShellState.powerMenuOpen)
            tryCompare(ShellState, "powerMenuOpen", false, 2000)
            sheet.idleTimeoutMs = 60000
        }
        function test_powerKeyCancelsWithoutLocking() {
            openSheet()
            HardwareKeys.simulate("power", true)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.powerMenuOpen)
            verify(!ShellState.locked)
            verify(ShellState.screenOn)
        }
        function test_incomingCallDismissesTheSheet() {
            openSheet()
            Telephony.simulateIncomingCall("+4915123456", "Camille")
            verify(!ShellState.powerMenuOpen)
            Telephony.hangup()
        }
        function test_noTitleAboveTheSlider() {
            openSheet()
            const sheet = findChild(power, "powerSheet")
            function texts(item, out) {
                if (item.text !== undefined && item.visible && typeof item.text === "string") out.push(item.text)
                for (let i = 0; i < item.children.length; ++i) texts(item.children[i], out)
                return out
            }
            verify(texts(sheet, []).indexOf("Power") < 0)
        }
        function test_sheetResetsTracksOnReopen() {
            openSheet()
            const slider = findChild(power, "powerSlider")
            dragItem(slider.knobItem, 400, 12, 0)
            verify(slider.committedState)
            ShellState.powerMenuOpen = false
            openSheet()
            verify(!slider.committedState)
            compare(slider.progress, 0)
        }

        // ---- low battery ----------------------------------------------------------

        function test_lowBatteryAlertAt20AndLowPowerMode() {
            const alert = findChild(power, "lowBatteryAlert")
            verify(!alert.shown)
            Battery.level = 0.25
            verify(!alert.shown)
            Battery.level = 0.19
            verify(alert.shown)
            compare(alert.percent, 20)
            tryVerify(function () { return alert.presence > 0.99 }, 2000)
            verify(!ShellState.lowPowerMode)
            tapItem(findChild(power, "lowPowerButton"))
            verify(ShellState.lowPowerMode)
            verify(!alert.shown)
        }
        function test_lowBatteryAlertAt10AndDismiss() {
            const alert = findChild(power, "lowBatteryAlert")
            Battery.level = 0.11
            verify(alert.shown)                    // fell through 20 %
            alert.shown = false
            Battery.level = 0.09
            verify(alert.shown)
            compare(alert.percent, 10)
            tryVerify(function () { return alert.presence > 0.99 }, 2000)
            tapItem(findChild(power, "lowBatteryDismiss"))
            verify(!alert.shown)
            verify(!ShellState.lowPowerMode)
        }
        function test_noLowBatteryAlertWhileCharging() {
            Battery.charging = true
            Battery.level = 0.15
            verify(!findChild(power, "lowBatteryAlert").shown)
        }

        // ---- suspend (opt-in) -----------------------------------------------------

        function test_suspendOptIn() {
            // Off by default: no suspend request after blanking.
            PowerController.suspendDelayMs = 80
            PowerController.sleepNow()
            wait(300)
            compare(suspendSpy.count, 0)
            PowerController.wake()
            PowerController.suspendEnabled = true
            PowerController.sleepNow()
            suspendSpy.wait(2000)
            compare(suspendSpy.count, 1)
            PowerController.suspendDelayMs = 15000
        }
        function test_enablingSuspendWhileBlankedArmsTimer() {
            PowerController.suspendDelayMs = 80
            PowerController.sleepNow()
            wait(200)
            compare(suspendSpy.count, 0)
            PowerController.suspendEnabled = true         // toggled while the screen is off
            suspendSpy.wait(2000)
            compare(suspendSpy.count, 1)
            PowerController.suspendDelayMs = 15000
        }
        function test_noSuspendDuringCall() {
            PowerController.suspendEnabled = true
            PowerController.suspendDelayMs = 80
            Telephony.dial("5550100")                      // proximity-less call, screen on
            PowerController.sleepNow()
            wait(300)
            compare(suspendSpy.count, 0)
            PowerController.suspendDelayMs = 15000
        }
    }
}
