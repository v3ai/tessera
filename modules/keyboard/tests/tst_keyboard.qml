import QtQuick
import QtTest
import Tessera.Core
import Tessera.Keyboard

Item {
    width: 393
    height: 851

    Keyboard { id: keyboard; anchors.fill: parent }

    TestCase {
        name: "Keyboard"
        when: windowShown

        function init() { ShellState.reset() }

        // Settings writes sound.keyboardClicks into settings.json; the keyboard follows without a restart.
        function test_settingsAppKeyboardClicksApplyLive() {
            verify(ExternalSettings.begin())
            compare(keyboard.clicksEnabled, true)
            ExternalSettings.writeJson("sound.keyboardClicks", false)
            tryCompare(keyboard, "clicksEnabled", false, 1000 * Session.timeoutScale)
            ExternalSettings.writeJson("sound.keyboardClicks", true)
            tryCompare(keyboard, "clicksEnabled", true, 1000 * Session.timeoutScale)
            ExternalSettings.end()
        }

        function test_hiddenUntilNeeded() {
            var panel = findChild(keyboard, "inputPanel")
            verify(panel)
            verify(!panel.active)
            compare(ShellState.keyboardVisible, false)
            compare(ShellState.keyboardHeight, 0)
        }
    }
}
