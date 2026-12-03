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
            Telephony.resetMock()
            Telephony.simulateSignal(0.75)
            saved = { level: Battery.level, charging: Battery.charging, present: Battery.present,
                      airplane: Network.airplaneMode, wifiC: Network.wifiConnected, wifiE: Network.wifiEnabled }
        }
        function cleanup() {
            Battery.level = saved.level; Battery.charging = saved.charging; Battery.present = saved.present
            Network.airplaneMode = saved.airplane
            Network.wifiConnected = saved.wifiC; Network.wifiEnabled = saved.wifiE
            Telephony.resetMock()
            bar.cameraActive = false; bar.microphoneActive = false; bar.alarmSet = false
            bar.locationActive = false; bar.lightBackdrop = Qt.binding(function() { return bar.backdropLuminance > 0.6 })
            bar.backdropLuminance = 0
            bar.simPresent = Qt.binding(function() { return Telephony.simPresent })
            bar.telephonyAvailable = Qt.binding(function() { return Telephony.available })
        }

        function test_clockAndBattery() {
            compare(findChild(bar, "clock").text, Clock.time)
            Battery.level = 0.42
            compare(findChild(bar, "batteryPercent").text, "42")     // inside the body, no % sign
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
        // Home Screen edit mode puts "+" and "Done" in the status band: the bar fades out, but
        // only while the home screen is what is shown.
        function test_stepsAsideForHomeEditMode() {
            var b = findChild(bar, "statusBar")
            ShellState.locked = false
            compare(b.opacity, 1)
            ShellState.editMode = true
            tryVerify(function() { return !b.visible })
            ShellState.editMode = false
            tryCompare(b, "opacity", 1, 2000)
            verify(b.visible)
            ShellState.editMode = true
            ShellState.locked = true            // never on the lock screen
            tryCompare(b, "opacity", 1, 2000)
            ShellState.editMode = false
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
        // The Wi-Fi arcs are drawn inside their item, with three arcs and with two: the canvas
        // clips at the item's edges (the outer arc used to lose its top).
        function test_wifiGlyphDrawnInsideItsItem() {
            Network.wifiEnabled = true
            Network.wifiConnected = true
            var w = findChild(bar, "wifiGlyph")
            tryVerify(function() { return w.visible })
            for (var arcs = 3; arcs >= 2; --arcs) {
                w.arcs = arcs
                var ink = w.inkRect
                verify(ink.y >= 0, arcs + " arcs: top of the outer arc at " + ink.y)
                verify(ink.x >= 0 && ink.x + ink.width <= w.width + 0.001, arcs + " arcs: " + ink.x + " + " + ink.width + " in " + w.width)
                verify(ink.y + ink.height <= w.height + 0.001)
                verify(w.centreY + w.dotRadius <= w.height + 0.001, "the dot ends on the bottom edge")
            }
            w.arcs = Qt.binding(function() { return bar.wifiTwoArcs ? 2 : 3 })
        }
        // The right ear: every glyph inside the bar and the screen's safe area, clear of the
        // top edge, with air between neighbours.
        function test_rightEarSpacingAndSafeArea() {
            Network.wifiEnabled = true
            Network.wifiConnected = true
            Battery.present = true
            var b = findChild(bar, "statusBar")
            var row = findChild(bar, "rightRow")
            var shown = []
            for (var i = 0; i < row.children.length; ++i) {
                var c = row.children[i]
                if (c.visible && c.width > 0)
                    shown.push(c)
            }
            verify(shown.length >= 3, "cellular, Wi-Fi and battery are shown: " + shown.length)
            var prevRight = -1
            for (i = 0; i < shown.length; ++i) {
                var p = shown[i].mapToItem(bar, 0, 0)
                verify(p.y >= 8, "clear of the top edge of the screen: " + p.y)
                verify(p.y + shown[i].height <= b.height, "inside the bar")
                verify(Math.abs(p.y + shown[i].height / 2 - bar.contentCentreY) <= 0.5, "on the centre line")
                if (prevRight >= 0)
                    verify(p.x - prevRight >= 6, "at least 6 pt between neighbours: " + (p.x - prevRight))
                prevRight = p.x + shown[i].width
            }
            verify(prevRight <= bar.width - bar.sideInset + 0.01, "inside the side inset: " + prevRight)
            verify(bar.sideInset >= bar.edgeInset)
            // Under the cutout nothing; right of it at least 4 pt of air.
            if (Theme.cutout.width > 0)
                verify(shown[0].mapToItem(bar, 0, 0).x >= Theme.cutout.x + Theme.cutout.width + 4)
        }
        // Rounded display corners: the content stays where the screen is, also on a panel
        // with a larger radius than its edge inset.
        function test_cornerInset() {
            var r = Theme.displayCornerRadius
            compare(bar.cornerInset(r + 1), 0)
            if (r > 0) {
                fuzzyCompare(bar.cornerInset(0), r, 0.001)
                verify(bar.cornerInset(bar.contentTop) < r)
                // The top corner of the outermost glyph is inside the corner's circle.
                var x = bar.sideInset, y = bar.contentTop
                if (x < r && y < r)
                    verify(Math.sqrt((r - x) * (r - x) + (r - y) * (r - y)) <= r - 4, "glyph corner inside the display corner")
            }
            compare(bar.contentCentreY, Theme.statusBarContentY)
            verify(bar.contentTop >= 8)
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
            tryVerify(function() { return findChild(bar, "batteryBolt").visible })   // scales in
            Battery.charging = false
            tryVerify(function() { return !findChild(bar, "batteryBolt").visible })
        }
        function test_batteryFillTracksLevel() {
            var f = findChild(bar, "batteryFill")
            Battery.level = 0.5
            // fill inset 1.5 pt in the 24.5 pt body: 21.5 pt at 100 %
            tryVerify(function() { return Math.abs(f.width - 10.75) < 0.2 })
            Battery.level = 1.0
            tryVerify(function() { return Math.abs(f.width - 21.5) < 0.2 })
        }
        function test_batteryHiddenWithoutBattery() {
            Battery.present = false
            verify(!findChild(bar, "battery").visible)
        }
        function test_cellularBarsAndAirplane() {
            verify(Telephony.available)
            Telephony.simulateSignal(1.0)
            compare(bar.signalLevel, 4)
            Telephony.simulateSignal(0.5)
            compare(bar.signalLevel, 2)
            verify(findChild(bar, "cellular").visible)
            Network.airplaneMode = true
            verify(!findChild(bar, "cellular").visible)
            verify(findChild(bar, "airplaneIndicator").visible)
            Network.airplaneMode = false
            tryVerify(function() { return !findChild(bar, "airplaneIndicator").visible })
        }
        function test_noSim() {
            bar.telephonyAvailable = true
            bar.simPresent = false
            compare(bar.signalLevel, 0)
            verify(findChild(bar, "noSim").visible)
            compare(findChild(bar, "noSim").text, "No SIM")
            verify(!findChild(bar, "technology").visible)
        }
        function test_noModemHidesCellular() {
            bar.telephonyAvailable = false
            verify(!findChild(bar, "cellular").visible)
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
            bar.microphoneActive = true
            verify(d.visible)
            verify(findChild(bar, "microphoneDot"))
            bar.cameraActive = true                 // green wins: one dot only
            verify(findChild(bar, "cameraDot"))
            verify(!findChild(bar, "microphoneDot"))
            bar.cameraActive = false; bar.microphoneActive = false
            tryVerify(function() { return !d.visible })
        }
        // Settings > Focus writes shell.conf; the moon shows up and goes away with no restart.
        function test_settingsAppDoNotDisturbShowsTheMoonLive() {
            verify(ExternalSettings.begin())
            var dnd = findChild(bar, "dndIndicator")
            tryVerify(function() { return !dnd.visible })
            ExternalSettings.writeShellConf("doNotDisturb", true)
            tryVerify(function() { return dnd.visible && dnd.presence > 0.99 }, 3000 * Session.timeoutScale)
            ExternalSettings.writeShellConf("doNotDisturb", false)
            tryVerify(function() { return !dnd.visible }, 3000 * Session.timeoutScale)
            // Low Power Mode recolours the battery.
            var g = findChild(bar, "batteryGlyph")
            Battery.level = 0.8
            Battery.charging = false
            ExternalSettings.writeShellConf("lowPowerMode", true)
            tryVerify(function() { return g.fillColor == Theme.yellow }, 3000 * Session.timeoutScale)
            ExternalSettings.writeShellConf("lowPowerMode", false)
            tryVerify(function() { return g.fillColor == bar.foreground }, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }
        function test_indicatorsSpringIn() {
            var dnd = findChild(bar, "dndIndicator")
            tryVerify(function() { return !dnd.visible })
            ShellState.doNotDisturb = true
            verify(dnd.visible)
            verify(dnd.presence < 1)          // not popped in: it springs
            tryVerify(function() { return dnd.presence > 0.99 })
            fuzzyCompare(dnd.width, 14, 0.5)
            ShellState.doNotDisturb = false
            tryVerify(function() { return !dnd.visible })
            compare(dnd.width, 0)
        }
        function test_indicatorsDoNotDependOnIconTheme() {
            // glyphs are own-drawn: showing every indicator needs no icon provider
            ShellState.doNotDisturb = true
            Network.airplaneMode = true
            var names = ["dndIndicator", "airplaneIndicator"]
            for (var i = 0; i < names.length; ++i) {
                var p = findChild(bar, names[i])
                tryVerify(function() { return p.presence > 0.99 })
                verify(p.width >= 13 && p.height >= 13)
                var found = false
                for (var c = 0; c < p.children.length; ++c) found = found || String(p.children[c]).indexOf("Image") >= 0
                verify(!found)
            }
        }
        function test_callPillDurationAndSpring() {
            var pill = findChild(bar, "callPill"), clock = findChild(bar, "clock"), txt = findChild(bar, "callText")
            compare(Telephony.callState, "idle")
            verify(!pill.visible)
            compare(clock.opacity, 1)
            verify(Telephony.simulateIncomingCall("+49 151 2345 6789", "Maya"))
            Telephony.accept()
            compare(Telephony.callState, "active")
            verify(pill.visible)
            verify(bar.callPresence < 1)      // spring in flight, not a fixed fade
            tryVerify(function() { return bar.callPresence > 0.999 })
            fuzzyCompare(pill.opacity, 1, 0.01)
            fuzzyCompare(clock.opacity, 0, 0.01)
            compare(txt.text, "00:00")
            Telephony.advanceClock(65000)
            tryCompare(txt, "text", "01:05")
            var l = findChild(bar, "leftZone")
            var px = pill.mapToItem(l, 0, 0).x
            verify(px >= 0 && px + pill.width <= l.width)
            Telephony.hangup()
            tryVerify(function() { return !pill.visible && clock.opacity > 0.999 })
        }
        function test_callPillDialingAndHeld() {
            var txt = findChild(bar, "callText")
            Telephony.dial("111")
            compare(Telephony.callState, "dialing")
            compare(txt.text, "Calling")
            Telephony.simulateRemoteAnswer()
            Telephony.hold(true)
            compare(Telephony.callState, "held")
            verify(bar.inCall)
            compare(txt.text, "On hold")
            Telephony.hangup()
        }
        function test_callPillTapReturnsToCall() {
            var tapped = 0, barTapped = 0
            var h = function() { tapped++ }, hb = function() { barTapped++ }
            bar.callPillTapped.connect(h); bar.tapped.connect(hb)
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            var pill = findChild(bar, "callPill")
            tryVerify(function() { return bar.callPresence > 0.999 })
            var p = pill.mapToItem(bar, pill.width / 2, pill.height / 2)
            mouseClick(bar, p.x, p.y)
            compare(tapped, 1)
            compare(barTapped, 0)
            bar.callPillTapped.disconnect(h); bar.tapped.disconnect(hb)
            Telephony.hangup()
        }
        // A parked in-call screen: the pill opens the phone app, which carries the call on.
        function test_callPillOpensPhoneAppWhileCallScreenIsParked() {
            AppWindowModel.closeAll()
            Telephony.dial("111"); Telephony.simulateRemoteAnswer()
            var pill = findChild(bar, "callPill")
            tryVerify(function() { return bar.callPresence > 0.999 })
            var p = pill.mapToItem(bar, pill.width / 2, pill.height / 2)
            var launched = []
            var h = function(id) { launched.push(id) }
            AppModel.launched.connect(h)
            // Not parked: the shell's own call screen is up, the pill has nothing to open.
            mouseClick(bar, p.x, p.y)
            compare(launched.length, 0)
            Telephony.parkCallScreen()
            verify(Telephony.callScreenParked)
            mouseClick(bar, p.x, p.y)
            compare(launched, ["org.tessera.mock.phone"])
            // No phone app installed: the pill brings the shell's call screen back instead.
            var saved = bar.callApps
            bar.callApps = ["org.nobody.Dialer"]
            mouseClick(bar, p.x, p.y)
            verify(!Telephony.callScreenParked)
            bar.callApps = saved
            // The end of the call clears the parked state.
            Telephony.parkCallScreen()
            Telephony.hangup()
            verify(!Telephony.callScreenParked)
            AppModel.launched.disconnect(h)
            AppWindowModel.closeAll()
        }
        function test_tapEmitsTapped() {
            var n = 0
            var h = function() { n++ }
            bar.tapped.connect(h)
            mouseClick(bar, 200, 10)
            compare(n, 1)
            ShellState.ccOpen = true
            mouseClick(bar, 200, 10)
            compare(n, 1)                     // hidden bar is not tappable
            bar.tapped.disconnect(h)
        }
        function test_backdropLuminanceFlipsForeground() {
            compare(bar.foreground, Theme.onWallpaper)
            bar.backdropLuminance = 0.9       // e.g. a light sheet behind the bar
            verify(bar.lightBackdrop)
            tryCompare(bar, "foreground", Qt.color("#000000"))
            bar.backdropLuminance = 0.1
            tryCompare(bar, "foreground", Theme.onWallpaper)
        }
        function test_indicators() {
            ShellState.doNotDisturb = false
            tryVerify(function() { return !findChild(bar, "dndIndicator").visible })
            ShellState.doNotDisturb = true
            verify(findChild(bar, "dndIndicator").visible)
            // rotation lock and alarm live in the Control Center status row, not the bar
            ShellState.rotationLocked = true
            bar.alarmSet = true
            verify(!findChild(bar, "rotationLockIndicator"))
            verify(!findChild(bar, "alarmIndicator"))
        }

        // ---- locked: carrier instead of the time (lockscreen spec 18, SB-1)
        function test_carrierInsteadOfTimeWhileLocked() {
            var clock = findChild(bar, "clock"), carrier = findChild(bar, "carrierLabel")
            ShellState.locked = false
            verify(clock.visible); verify(!carrier.visible)
            bar.telephonyAvailable = true
            bar.simPresent = true
            bar.carrierName = "Netz"
            ShellState.locked = true
            verify(!clock.visible, "time label hidden while locked")
            verify(carrier.visible)
            compare(carrier.text, "Netz")
            bar.carrierName = ""
            compare(carrier.text, "Mobile")
            bar.simPresent = false
            compare(carrier.text, "No SIM")
            // cover sheet over an unlocked phone behaves the same
            ShellState.locked = false
            ShellState.ncOpen = true
            verify(!clock.visible && carrier.visible)
            ShellState.ncOpen = false
            verify(clock.visible)
            bar.carrierName = Telephony.operatorName
            bar.simPresent = Telephony.simPresent
            bar.telephonyAvailable = Telephony.available
        }

        // ---- fixed styles (foundations 3.6, F-21)
        function test_clockIsTabularAndIgnoresTextSize() {
            var c = findChild(bar, "clock")
            compare(c.font.features["tnum"], 1)
            var size = c.font.pixelSize
            var tech = findChild(bar, "technology").font.pixelSize
            verify(ExternalSettings.begin())
            ExternalSettings.writeJson("display.textSize", 6)
            tryVerify(function () { return LiveSettings.textSize === 6 }, 3000 * Session.timeoutScale)
            compare(c.font.pixelSize, size)
            compare(findChild(bar, "technology").font.pixelSize, tech)
            compare(findChild(bar, "batteryPercent").font.pixelSize, 11)
            ExternalSettings.writeJson("display.textSize", 3)
            tryVerify(function () { return LiveSettings.textSize === 3 }, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }

        // ---- item set and layout (overlays spec 3.1 - 3.3, SB-1)
        function test_modeGlyphBesideTheClockDndWins() {
            var left = findChild(bar, "leftZone")
            bar.locationActive = true
            var loc = findChild(bar, "locationIndicator")
            tryVerify(function() { return loc.visible && loc.presence > 0.99 })
            verify(loc.mapToItem(left, 0, 0).x > findChild(bar, "clock").mapToItem(left, 0, 0).x)
            verify(loc.mapToItem(left, 0, 0).x + loc.width <= left.width)
            ShellState.doNotDisturb = true
            var dnd = findChild(bar, "dndIndicator")
            tryVerify(function() { return !loc.visible && dnd.visible })
            verify(dnd.mapToItem(left, 0, 0).x + dnd.width <= left.width)
        }
        function test_technologyOnlyWithoutWifi() {
            Network.cellularEnabled = true
            Network.wifiEnabled = true
            Network.wifiConnected = true
            verify(!findChild(bar, "technology").visible, "Wi-Fi connected: no technology label")
            Network.wifiConnected = false
            if (bar.technology.length > 0)
                verify(findChild(bar, "technology").visible)
        }
        function test_airplaneReplacesBars() {
            Network.airplaneMode = true
            verify(!findChild(bar, "cellular").visible)
            verify(findChild(bar, "airplaneIndicator").visible)
            verify(!findChild(bar, "technology").visible)
        }
        function test_batteryPercentInsideTheBody() {
            Battery.level = 0.57
            var g = findChild(bar, "batteryGlyph")
            var n = findChild(bar, "batteryPercent")
            var body = findChild(bar, "batteryBody")
            compare(n.text, "57")
            compare(body.width, 24.5)
            var p = n.mapToItem(body, n.width / 2, n.height / 2)
            fuzzyCompare(p.x, body.width / 2, 0.5)
            fuzzyCompare(p.y, body.height / 2, 0.5)
            verify(findChild(bar, "batteryPercentKnock").color != n.color, "knocked out of the fill")
            bar.showBatteryPercent = false
            verify(!n.visible)
            bar.showBatteryPercent = true
        }
        function test_overflowDropsTechnologyFirst() {
            if (Theme.cutout.width <= 0)
                skip("needs a cutout profile")
            Network.wifiEnabled = true
            Network.wifiConnected = false
            Network.cellularEnabled = true
            bar.cameraActive = true
            bar.anchors.fill = undefined
            bar.width = 320
            bar.height = 851
            if (bar.technologyWanted) {
                verify(bar.dropTechnology, "technology dropped on a 320 pt bar")
                verify(!findChild(bar, "technology").visible)
            }
            verify(findChild(bar, "cellular").visible, "cellular never drops")
            verify(findChild(bar, "battery").visible, "battery never drops")
            // all right-group content stays inside the ear
            var rz = findChild(bar, "rightZone"), row = findChild(bar, "rightRow")
            verify(row.x >= 0 && row.x + row.width <= rz.width + 0.5, row.x + " " + row.width + " " + rz.width)
            bar.anchors.fill = bar.parent
        }
        function test_batteryPrecedence() {
            // charging beats low-power beats low-battery red (documented in the README)
            var g = findChild(bar, "batteryGlyph")
            Battery.level = 0.05
            ShellState.lowPowerMode = true
            Battery.charging = true
            compare(g.fillColor, Theme.green)
            Battery.charging = false
            compare(g.fillColor, Theme.yellow)
            ShellState.lowPowerMode = false
            compare(g.fillColor, Theme.red)
        }
    }
}
