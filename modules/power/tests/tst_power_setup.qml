import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Power

// While the setup assistant runs, the power key and idle timeout blank the screen but do not
// lock the phone (a lock screen would be waiting under setup when it finishes).
Item {
    id: top
    width: 393
    height: 851

    PowerLayer { id: power; anchors.fill: parent }

    TestCase {
        name: "PowerSetup"
        when: windowShown

        function init() {
            ShellState.reset()
            PowerController.wake()
        }
        function cleanup() {
            PowerController.unlockedTimeoutMs = 30000
            ShellState.reset()
            PowerController.wake()
        }

        function test_powerKeyDuringSetupDoesNotLock() {
            ShellState.setupComplete = false
            HardwareKeys.click("power")
            verify(!ShellState.screenOn)
            verify(!ShellState.locked)
        }
        function test_powerKeyAfterSetupLocks() {
            ShellState.setupComplete = true
            HardwareKeys.click("power")
            verify(!ShellState.screenOn)
            verify(ShellState.locked)
        }
        function test_idleDuringSetupDoesNotLock() {
            ShellState.setupComplete = false
            PowerController.unlockedTimeoutMs = 150
            tryVerify(function() { return !ShellState.screenOn }, 3000 * Session.timeoutScale)
            verify(!ShellState.locked)
        }
    }
}
