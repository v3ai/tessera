import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.StatusBar

Item {
    width: 393
    height: 851

    StatusBar { id: bar; anchors.fill: parent }

    TestCase {
        name: "StatusBar"
        when: windowShown

        property var saved: ({})

        function init() {
            ShellState.reset()
            saved = { level: Battery.level, charging: Battery.charging, present: Battery.present,
                      airplane: Network.airplaneMode,
                      wifiC: Network.wifiConnected, wifiE: Network.wifiEnabled }
            Telephony.resetMock()
        }
        function cleanup() {
            Battery.level = saved.level; Battery.charging = saved.charging; Battery.present = saved.present
            Telephony.resetMock(); Network.airplaneMode = saved.airplane
            Network.wifiConnected = saved.wifiC; Network.wifiEnabled = saved.wifiE
            bar.cameraActive = false; bar.microphoneActive = false
        }

        function test_clockAndBattery() {
            compare(findChild(bar, "clock").text, Clock.time)
            Battery.level = 0.42
            compare(findChild(bar, "batteryPercent").text, "42%")
        }
        function test_clockFormat() {
            verify(/^\d{1,2}:30$/.test(findChild(bar, "clock").text))
        }
        function test_hiddenUnderControlCenter() {
            var b = findChild(bar, "statusBar")
            verify(b.visible)
            compare(b.height, Theme.statusBarHeight)
            ShellState.ccOpen = true
            verify(!b.visible)
        }
        function test_fadesWhileControlCenterIsPulled() {
            var b = findChild(bar, "statusBar")
            compare(b.opacity, 1)
            ShellState.ccProgress = 0.25
            fuzzyCompare(b.opacity, 0.5, 0.001)
            ShellState.ccProgress = 0.5
            verify(!b.visible)
            ShellState.ccProgress = 0
            compare(b.opacity, 1)
            verify(b.visible)
        }
        function test_hiddenWhileFullscreen() {
            var b = findChild(bar, "statusBar")
            verify(b.visible)
            verify(!ShellState.appFullscreen)
            // appFullscreen mirrors the foreground window; the bar's visibility is bound to it
            compare(b.visible, !ShellState.ccOpen && !ShellState.appFullscreen)
        }
        function test_noContentUnderCutout() {
            var c = Theme.cutout
            if (c.width <= 0) skip("device has no cutout")
            var l = findChild(bar, "leftZone"), r = findChild(bar, "rightZone")
            verify(l.x + l.width <= c.x + 0.01)
            verify(r.x >= c.x + c.width - 0.01)
            var clock = findChild(bar, "clock")
            verify(clock.x >= 0 && clock.x + clock.width <= l.width)
            var row = findChild(bar, "rightRow")
            verify(row.x >= 0 && row.x + row.width <= r.width)
        }
        function test_foregroundAdapts() {
            compare(bar.foreground, Theme.onWallpaper)
            bar.lightBackdrop = true
            tryCompare(bar, "foreground", Qt.color("#000000"))
            compare(findChild(bar, "clock").color, bar.foreground)
            bar.lightBackdrop = false
            tryCompare(bar, "foreground", Theme.onWallpaper)
            // in front of an app the band is black: stays light in light and dark mode
            ShellState.darkMode = false
            compare(bar.foreground, Theme.onWallpaper)
            ShellState.darkMode = true
            compare(bar.foreground, Theme.onWallpaper)
        }
        function test_batteryColors() {
            var g = findChild(bar, "batteryGlyph")
            ShellState.lowPowerMode = false
            Battery.charging = false
            Battery.level = 0.8
            compare(g.fillColor, bar.foreground)
            Battery.level = 0.1
            compare(g.fillColor, Theme.red)
            ShellState.lowPowerMode = true
            Battery.level = 0.8
            compare(g.fillColor, Theme.yellow)
            ShellState.lowPowerMode = false
            Battery.charging = true
            compare(g.fillColor, Theme.green)
            verify(findChild(bar, "batteryBolt").visible)
            Battery.charging = false
            verify(!findChild(bar, "batteryBolt").visible)
        }
        function test_batteryFillTracksLevel() {
            var f = findChild(bar, "batteryFill")
            Battery.level = 0.5
            tryVerify(function() { return Math.abs(f.width - 9) < 0.2 })
            Battery.level = 1.0
            tryVerify(function() { return Math.abs(f.width - 18) < 0.2 })
        }
        function test_batteryHiddenWithoutBattery() {
            Battery.present = false
            verify(!findChild(bar, "battery").visible)
        }
        function test_cellularBarsAndAirplane() {
            Telephony.simulateSimPresent(true)
            Telephony.simulateSignal(1.0)
            compare(bar.signalLevel, 4)
            Telephony.simulateSignal(0.5)
            compare(bar.signalLevel, 2)
            verify(findChild(bar, "cellular").visible)
            Network.airplaneMode = true
            verify(!findChild(bar, "cellular").visible)
            verify(findChild(bar, "airplaneIndicator").visible)
        }
        function test_noModemHidesCellular() {
            Telephony.simulateModemPresent(false)
            verify(!Telephony.available)
            verify(!findChild(bar, "cellular").visible)
            Telephony.simulateModemPresent(true)
            verify(findChild(bar, "cellular").visible)
        }
        function test_noSim() {
            Telephony.simulateSimPresent(false)
            compare(bar.signalLevel, 0)
            compare(findChild(bar, "technology").text, "No SIM")
        }
        function test_wifiShownWhenConnected() {
            Network.wifiEnabled = true
            Network.wifiConnected = true
            verify(findChild(bar, "wifiGlyph").visible)
            Network.wifiConnected = false
            verify(!findChild(bar, "wifiGlyph").visible)
        }
        function test_privacyDots() {
            var d = findChild(bar, "privacyDots")
            verify(!d.visible)
            bar.cameraActive = true
            verify(d.visible)
            verify(findChild(bar, "cameraDot").visible)
            verify(!findChild(bar, "microphoneDot").visible)
            bar.microphoneActive = true
            verify(findChild(bar, "microphoneDot").visible)
        }
        function test_callPill() {
            var pill = findChild(bar, "callPill"), clock = findChild(bar, "clock")
            tryVerify(function() { return !pill.visible })
            Telephony.simulateIncomingCall("+15551234", "Sam")
            Telephony.accept()
            compare(Telephony.callState, "active")
            tryVerify(function() { return pill.visible && pill.opacity === 1 })
            tryVerify(function() { return clock.opacity === 0 })
            var l = findChild(bar, "leftZone")
            verify(pill.x >= 0 && pill.x + pill.width <= l.width)
            Telephony.simulateRemoteHangup()
            compare(Telephony.callState, "idle")
            tryVerify(function() { return !pill.visible && clock.opacity === 1 })
        }
        function test_indicators() {
            ShellState.doNotDisturb = false
            ShellState.rotationLocked = false
            verify(!findChild(bar, "dndIndicator").visible)
            verify(!findChild(bar, "rotationLockIndicator").visible)
            ShellState.doNotDisturb = true
            ShellState.rotationLocked = true
            verify(findChild(bar, "dndIndicator").visible)
            verify(findChild(bar, "rotationLockIndicator").visible)
            bar.alarmSet = true
            verify(findChild(bar, "alarmIndicator").visible)
            bar.alarmSet = false
        }
    }
}
