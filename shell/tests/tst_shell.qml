import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.Power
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

        function test_homeKey() {
            AppModel.launch("org.tessera.mock.music")
            HardwareKeys.click("home")
            verify(!ShellState.appVisible)
        }
    }
}
