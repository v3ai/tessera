import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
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
            "lockscreen", "notificationcenter", "call", "statusbar", "banners", "controlcenter", "osd", "power",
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
            // underlay slots are children of the underlay item (z 0)
            return s.parent.objectName === "underlay" ? s.z - 1000 : s.z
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
        }

        function test_homeKey() {
            AppModel.launch("org.tessera.mock.music")
            HardwareKeys.click("home")
            verify(!ShellState.appVisible)
        }
    }
}
