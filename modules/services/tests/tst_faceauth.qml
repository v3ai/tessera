import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services

// FaceAuth policy, triggers and the mock backend (docs/specs/biometrics.md 3.5, 5, 10.2).
TestCase {
    id: tc
    name: "FaceAuth"

    readonly property real hour: 3600 * 1000
    property real t0: 1000 * hour

    SignalSpy { id: finished; target: FaceAuth; signalName: "scanFinished" }

    function at(ms) { FaceAuth.setClockForTesting(ms, "boot-a") }

    // Enrolled, enabled, passcode on, passcode unlock just now, locked with the screen on.
    function ready() {
        PasscodeAuth.passcodeSet = true
        FaceAuth.mockEnrolled = true
        FaceAuth.enabled = true
        FaceAuth.mockLatencyMs = 10
        FaceAuth.notePasscodeUnlock()
        ShellState.locked = true
        compare(FaceAuth.requireReason, "")
        verify(FaceAuth.allowed)
        finished.clear()
    }

    function wake() {
        ShellState.screenOn = false
        ShellState.screenOn = true
    }

    function scanTo(result) {
        var n = finished.count
        verify(FaceAuth.scan("tap"))
        tryCompare(finished, "count", n + 1)
        compare(finished.signalArguments[n][0], result)
    }

    function init() {
        ShellState.reset()
        Display.simulateProximity(false)
        FaceAuth.resetForTesting()
        PasscodeAuth.reset()
        at(t0)
    }

    function cleanup() {
        ShellState.reset()
        FaceAuth.resetForTesting()
        PasscodeAuth.passcodeSet = false
        FaceAuth.setClockForTesting(-1, "")
        Display.simulateProximity(false)
    }

    function test_mockDefaults() {
        compare(FaceAuth.backend, "mock")
        verify(FaceAuth.available)
        verify(!FaceAuth.enrolled)
        verify(!FaceAuth.enabled)
        verify(!FaceAuth.allowed)
        compare(FaceAuth.state, FaceAuth.FaceIdle)
        verify(Registry.has("FaceAuth"))
        ShellState.locked = true
        verify(!FaceAuth.scan("tap")) // not allowed: nothing starts
        compare(FaceAuth.state, FaceAuth.FaceIdle)
    }

    function test_wakeStartsAScanThatMatches() {
        ready()
        wake()
        verify(FaceAuth.scanning)
        compare(FaceAuth.scanReason, "wake")
        tryCompare(FaceAuth, "matched", true)
        compare(FaceAuth.state, FaceAuth.FaceMatched)
        compare(finished.signalArguments[0][0], "matched")
        // One automatic scan per wake.
        verify(!FaceAuth.scan("wake"))
        // Matched ends when the screen turns off.
        ShellState.screenOn = false
        compare(FaceAuth.state, FaceAuth.FaceIdle)
        verify(!FaceAuth.matched)
    }

    function test_wakeForAnEventIsAnEventScan() {
        ready()
        ShellState.screenOn = false
        ShellState.requestWake("notification")
        ShellState.screenOn = true
        compare(FaceAuth.scanReason, "event")
        tryCompare(FaceAuth, "matched", true)
    }

    function test_noScanWhileUnlockedOrScreenOff() {
        ready()
        ShellState.screenOn = false
        verify(!FaceAuth.scan("tap"))
        ShellState.screenOn = true
        FaceAuth.cancel()
        ShellState.locked = false
        verify(!FaceAuth.scan("tap"))
    }

    function test_fiveFailuresRequireThePasscode() {
        ready()
        FaceAuth.mockResult = "nomatch"
        for (var i = 1; i <= 5; ++i) {
            scanTo("failed")
            compare(FaceAuth.state, FaceAuth.FaceFailed)
            compare(FaceAuth.failedAttempts, i)
        }
        verify(FaceAuth.passcodeRequired)
        compare(FaceAuth.requireReason, "faceFailures")
        verify(!FaceAuth.allowed)
        verify(!FaceAuth.scan("tap"))
        FaceAuth.notePasscodeUnlock()
        compare(FaceAuth.failedAttempts, 0)
        compare(FaceAuth.requireReason, "")
    }

    function test_noFaceDarkAndBusyDoNotCount() {
        ready()
        var results = { "noface": "noFace", "dark": "tooDark", "busy": "cameraBusy" }
        for (var r in results) {
            FaceAuth.mockResult = r
            for (var i = 0; i < 2; ++i)
                scanTo(results[r])
        }
        compare(FaceAuth.state, FaceAuth.FaceCameraBusy)
        compare(FaceAuth.failedAttempts, 0)
        verify(FaceAuth.allowed)
    }

    function test_anyUnlockClearsFailures() {
        ready()
        FaceAuth.mockResult = "nomatch"
        scanTo("failed")
        scanTo("failed")
        compare(FaceAuth.failedAttempts, 2)
        ShellState.locked = false // unlocked with the passcode (inferred: no note)
        compare(FaceAuth.failedAttempts, 0)
    }

    function test_newBootRequiresThePasscode() {
        ready()
        FaceAuth.setClockForTesting(t0 + 1000, "boot-b")
        compare(FaceAuth.requireReason, "boot")
        verify(!FaceAuth.allowed)
        FaceAuth.notePasscodeUnlock()
        compare(FaceAuth.requireReason, "")
    }

    function test_idleFor48Hours() {
        ready()
        at(t0 + 47 * hour)
        compare(FaceAuth.requireReason, "")
        at(t0 + 48 * hour + 1000)
        compare(FaceAuth.requireReason, "idle")
        verify(!FaceAuth.scan("tap"))
    }

    function test_passcodeAgeUnlessFaceWasRecent() {
        ready()
        // Face unlocks every 40 h keep the idle rule quiet.
        for (var h = 40; h <= 154; h += 38) {
            at(t0 + h * hour)
            FaceAuth.noteUnlock("face")
        }
        at(t0 + 157 * hour) // 157 h since the passcode, face 3 h ago
        compare(FaceAuth.requireReason, "")
        at(t0 + 159 * hour) // face 5 h ago
        compare(FaceAuth.requireReason, "passcodeAge")
        FaceAuth.notePasscodeUnlock()
        compare(FaceAuth.requireReason, "")
    }

    function test_powerMenuIsLockdown() {
        ready()
        ShellState.powerMenuOpen = true
        compare(FaceAuth.requireReason, "lockdown")
        ShellState.powerMenuOpen = false
        compare(FaceAuth.requireReason, "lockdown") // until the passcode
        FaceAuth.notePasscodeUnlock()
        compare(FaceAuth.requireReason, "")
    }

    function test_settingsChangesNeedThePasscode() {
        ready()
        FaceAuth.enabled = false
        verify(!FaceAuth.allowed)
        FaceAuth.enabled = true
        compare(FaceAuth.requireReason, "settings")
        FaceAuth.notePasscodeUnlock()
        FaceAuth.requireBlink = true   // raising protection: no passcode needed
        compare(FaceAuth.requireReason, "")
        FaceAuth.requireBlink = false
        compare(FaceAuth.requireReason, "settings")
    }

    function test_passcodeDelayBlocksFace() {
        ready()
        PasscodeAuth.lockoutScale = 0.01
        for (var i = 1; i <= 5; ++i) {
            PasscodeAuth.verify("000000")
            tryCompare(PasscodeAuth, "failedAttempts", i)
            tryCompare(PasscodeAuth, "busy", false)
        }
        verify(PasscodeAuth.lockedOut)
        compare(FaceAuth.requireReason, "lockout")
        PasscodeAuth.reset()
        PasscodeAuth.lockoutScale = 1
        compare(FaceAuth.requireReason, "")
    }

    function test_screenOffCancels() {
        ready()
        FaceAuth.mockResult = "hang"
        verify(FaceAuth.scan("tap"))
        verify(FaceAuth.scanning)
        ShellState.screenOn = false
        verify(!FaceAuth.scanning)
        compare(finished.signalArguments[0][0], "cancelled")
    }

    function test_unlockCancels() {
        ready()
        FaceAuth.mockResult = "hang"
        verify(FaceAuth.scan("pad"))
        ShellState.locked = false
        verify(!FaceAuth.scanning)
        compare(FaceAuth.state, FaceAuth.FaceIdle)
    }

    function test_callCancels() {
        ready()
        FaceAuth.mockResult = "hang"
        verify(FaceAuth.scan("tap"))
        verify(Telephony.simulateIncomingCall("+15550100"))
        verify(!FaceAuth.scanning)
        verify(!FaceAuth.scan("tap")) // no camera during calls
        Telephony.hangup()
        tryCompare(Telephony, "callState", "idle")
    }

    function test_proximitySkipsTheWakeScan() {
        ready()
        ShellState.screenOn = false
        Display.simulateProximity(true)
        ShellState.screenOn = true
        verify(!FaceAuth.scanning)
        compare(finished.count, 0)
        // A deliberate tap still scans.
        Display.simulateProximity(false)
        verify(FaceAuth.scan("tap"))
        tryCompare(FaceAuth, "matched", true)
        // Covering the sensor during an automatic scan cancels it.
        FaceAuth.mockResult = "hang"
        wake()
        verify(FaceAuth.scanning)
        Display.simulateProximity(true)
        verify(!FaceAuth.scanning)
    }

    function test_requireBlinkAwaitsTheBlink() {
        ready()
        FaceAuth.requireBlink = true
        FaceAuth.mockLatencyMs = 200
        verify(FaceAuth.scan("tap"))
        tryCompare(FaceAuth, "state", FaceAuth.FaceAwaitingBlink)
        verify(FaceAuth.scanning)
        tryCompare(FaceAuth, "state", FaceAuth.FaceMatched)
    }

    function test_screenshotHooks() {
        FaceAuth.mockState = "FaceMatched"
        compare(FaceAuth.state, FaceAuth.FaceMatched)
        FaceAuth.mockState = FaceAuth.FaceFailed
        compare(FaceAuth.state, FaceAuth.FaceFailed)
        FaceAuth.mockState = ""
        compare(FaceAuth.state, FaceAuth.FaceIdle)
        FaceAuth.mockRequireReason = "boot"
        compare(FaceAuth.requireReason, "boot")
        verify(FaceAuth.passcodeRequired)
        FaceAuth.mockRequireReason = ""
    }
}
