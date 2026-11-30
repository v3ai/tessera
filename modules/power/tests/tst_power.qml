import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Power

Item {
    id: top
    width: 393
    height: 851

    PowerLayer { id: power; anchors.fill: parent }

    TestCase {
        name: "Power"
        when: windowShown

        function resetAll() {
            ShellState.reset()
            PowerController.unlockedTimeoutMs = 30000
            PowerController.lockedTimeoutMs = 10000
            PowerController.idleInhibitors = 0
            PowerController.proximityNear = false
            PowerController.suspendEnabled = false
            Telephony.resetMock()
            PowerController.wake()
        }
        function activeCall() {
            Telephony.simulateIncomingCall("+15551234", "Sam")
            Telephony.accept()
            compare(Telephony.callState, "active")
        }
        function init() {
            resetAll()
            HardwareKeys.longPressMs = 50
        }
        function cleanup() {
            HardwareKeys.longPressMs = 600
            resetAll()
        }

        function test_shortPressBlanksAndLocks() {
            verify(!ShellState.locked)
            verify(ShellState.screenOn)
            HardwareKeys.click("power")
            verify(ShellState.locked)
            verify(!ShellState.screenOn)
            verify(findChild(power, "blankCover").visible)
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
        function test_longPressOpensSheet() {
            HardwareKeys.simulate("power", true)
            tryCompare(ShellState, "powerMenuOpen", true, 2000)
            HardwareKeys.simulate("power", false)
            verify(!ShellState.locked)
            verify(ShellState.screenOn)
            verify(findChild(power, "powerSheet").visible)
        }
        function test_defaultTimeouts() {
            compare(PowerController.unlockedTimeoutMs, 30000)
            compare(PowerController.lockedTimeoutMs, 10000)
            ShellState.locked = false
            compare(PowerController.currentTimeoutMs, 30000)
            ShellState.locked = true
            compare(PowerController.currentTimeoutMs, 10000)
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
        function test_touchWakesBlankedScreenAndIsSwallowed() {
            PowerController.sleepNow()
            verify(!ShellState.screenOn)
            mouseClick(top, 100, 100)
            verify(ShellState.screenOn)
            verify(ShellState.locked)
        }
        function test_wakeForEvent() {
            PowerController.sleepNow()
            PowerController.wakeForEvent()
            verify(ShellState.screenOn)
            verify(ShellState.locked)
        }
        function test_powerMenuHoldsScreenOn() {
            PowerController.unlockedTimeoutMs = 120
            ShellState.powerMenuOpen = true
            wait(400)
            verify(ShellState.screenOn)
            ShellState.powerMenuOpen = false
            tryCompare(ShellState, "screenOn", false, 2000)
        }

        function test_proximityBlanksDuringCallOnly() {
            PowerController.proximityNear = true
            verify(ShellState.screenOn)             // no call: ignored
            activeCall()
            verify(!ShellState.screenOn)
            verify(PowerController.proximityBlanked)
            verify(!ShellState.locked)              // blank, do not lock
            mouseClick(top, 100, 100)
            verify(!ShellState.screenOn)            // ear touches do not wake
            PowerController.proximityNear = false
            verify(ShellState.screenOn)
        }
        function test_callKeepsScreenOnPastTimeout() {
            activeCall()
            PowerController.unlockedTimeoutMs = 120
            wait(400)
            verify(ShellState.screenOn)
        }

        function test_incomingCallWakesAndShowsCardOnLockScreen() {
            PowerController.sleepNow()
            verify(!ShellState.screenOn)
            Telephony.simulateIncomingCall("+15551234", "Sam")
            verify(ShellState.screenOn)
            verify(ShellState.locked)
            verify(findChild(power, "incomingCall").visible)
        }
        function test_incomingCallDeclineAndAccept() {
            Telephony.simulateIncomingCall("+15551234", "Sam")
            var call = findChild(power, "incomingCall")
            verify(call.visible)
            var decline = findChild(power, "declineCall")
            mouseClick(decline, decline.width / 2, decline.height / 2)
            compare(Telephony.callState, "idle")
            verify(!call.visible)

            Telephony.simulateIncomingCall("+15551234", "Sam")
            var accept = findChild(power, "acceptCall")
            mouseClick(accept, accept.width / 2, accept.height / 2)
            compare(Telephony.callState, "active")
            verify(!call.visible)
            Telephony.simulateRemoteHangup()
            compare(Telephony.callState, "idle")
        }

        SignalSpy { id: suspendSpy; target: PowerController; signalName: "suspendRequested" }
        function test_suspendOptIn() {
            // Off by default: no suspend request after blanking.
            suspendSpy.clear()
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
    }
}
