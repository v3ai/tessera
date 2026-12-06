import QtQuick
import QtTest
import Tessera.Core
import Tessera.Services
import Tessera.ControlCenter

Item {
    id: root
    width: 393
    height: 851

    // Stand-in for the home screen / app below the overlay.
    Item {
        id: below
        anchors.fill: parent
        property int taps: 0
        property int drags: 0
        TapHandler { onTapped: below.taps++ }
        DragHandler { target: null; onActiveChanged: if (active) below.drags++ }
    }

    ControlCenter { id: cc; anchors.fill: parent }

    TestCase {
        name: "ControlCenter"
        when: windowShown

        property var saved: ({})

        function init() {
            ShellState.reset()
            ShellState.setupComplete = true
            saved = {
                airplane: Network.airplaneMode, cellular: Network.cellularEnabled, wifi: Network.wifiEnabled,
                hotspot: Network.hotspotEnabled, bt: Bluetooth.enabled, brightness: Display.brightness,
                night: Display.nightShift, volume: Audio.volume, muted: Audio.muted, flash: Flashlight.on,
                playing: Media.playing, artUrl: Media.artUrl
            }
        }
        function cleanup() {
            TouchTune.force = -1
            Network.airplaneMode = saved.airplane; Network.cellularEnabled = saved.cellular
            Network.wifiEnabled = saved.wifi; Network.hotspotEnabled = saved.hotspot
            Bluetooth.enabled = saved.bt; Display.brightness = saved.brightness
            Display.nightShift = saved.night; Audio.volume = saved.volume; Audio.muted = saved.muted
            Flashlight.on = saved.flash; Media.playing = saved.playing; Media.artUrl = saved.artUrl
            ShellState.ccOpen = false
            tryVerify(function () { return !cc.animating && cc.shown === 0 })
        }

        function openCC() {
            ShellState.ccOpen = true
            tryVerify(function () { return !cc.animating && cc.shown === 1 })
        }
        function item(name) {
            var it = findChild(cc, name)
            verify(it !== null, name + " exists")
            return it
        }
        function center(it) { return it.mapToItem(root, it.width / 2, it.height / 2) }
        function tapItem(name) {
            var p = center(item(name))
            mouseClick(root, p.x, p.y)
        }
        function drag(x, y0, y1, steps, pause) {
            mousePress(root, x, y0)
            for (var i = 1; i <= steps; ++i) {
                mouseMove(root, x, y0 + (y1 - y0) * i / steps)
                wait(pause === undefined ? 5 : pause)
            }
        }

        // ------------------------------------------------------------- gesture
        // ---- resampling on (TouchTune.force 1), uneven report timing. The tests below end in the same
        // state as their resampling-off twins; while an edge area follows the finger, its distance /
        // lateral never go back, never run ahead of the finger and lag it by at most
        // (segment speed x (Theme.edge.resampleOffsetMs + 4 ms of handler delay on a loaded host) + 1 pt). `areaName` "": no EdgeSwipeArea to check.
        function rsDrag(owner, areaName, pts, stepMs, restMs) {
            if (Session.timeoutScale > 1)
                skip("needs real-time event delivery (finger velocity)")
            TouchTune.force = 1
            verify(Theme.edge.resample)
            var area = areaName === "" ? null : findChild(owner, areaName)
            if (areaName !== "")
                verify(area, areaName)
            var x0 = pts[0][0], y0 = pts[0][1]
            var edgeDown = area && area.edge === 0     // TopEdge: inward is +y
            var last = pts[pts.length - 1]
            var tot = [(edgeDown ? 1 : -1) * (last[1] - y0), last[0] - x0]
            var prevRaw = [0, 0], prevShown = [0, 0], tPrev = Date.now(), checked = 0, prevSpeed = [0, 0]
            mousePress(root, x0, y0)
            for (var i = 1; i < pts.length; ++i) {
                mouseMove(root, pts[i][0], pts[i][1], stepMs * (i % 2 ? 0.7 : 1.3))
                var now = Date.now()
                var raw = [(edgeDown ? 1 : -1) * (pts[i][1] - y0), pts[i][0] - x0]
                if (area && area.active) {
                    var shown = [area.distance, area.lateral]
                    for (var a = 0; a < 2; ++a) {
                        if (Math.abs(tot[a]) < 3)
                            continue
                        var sg = tot[a] > 0 ? 1 : -1
                        // pt/ms; a late event (loaded host) stretches the segment: allow the faster of this and the last
                        var speed = Math.max(prevSpeed[a], Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev))
                        prevSpeed[a] = Math.abs(raw[a] - prevRaw[a]) / Math.max(1, now - tPrev)
                        var lag = (raw[a] - shown[a]) * sg
                        verify(lag >= -1, "ahead of the finger by " + (-lag) + " at move " + i + " axis " + a)
                        verify(lag <= speed * (Theme.edge.resampleOffsetMs + 4) + 1,
                               "lag " + lag + " > speed " + speed + " x 9 ms + 1 at move " + i + " axis " + a)
                        if (checked > 0)
                            verify((shown[a] - prevShown[a]) * sg >= -0.01, "moved back at move " + i + " axis " + a)
                    }
                    prevShown = shown
                    ++checked
                }
                prevRaw = raw
                tPrev = now
            }
            if (area)
                verify(checked > 0, "the gesture was never followed")
            if (restMs > 0)
                wait(restMs)
            mouseRelease(root, last[0], last[1])
        }
        function rsLine(x0, y0, x1, y1, steps) {
            var pts = []
            for (var i = 0; i <= steps; ++i)
                pts.push([x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps])
            return pts
        }

        function test_resampledPullOpensAndSwipeUpCloses() {
            rsDrag(cc, "ccGesture", rsLine(340, 10, 340, 210, 10), 16, 0)
            verify(ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 1 && !cc.animating })
            rsDrag(cc, "", rsLine(300, 600, 300, 12, 12), 16, 0)
            verify(!ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 0 })
        }
        function test_resampledShortSlowPullSpringsBack() {
            rsDrag(cc, "ccGesture", rsLine(340, 10, 340, 70, 6), 30, 120)
            verify(!ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 0 && !cc.animating })
        }

        function test_pullDownFromTopRightOpens() {
            mousePress(root, 340, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 340, 10 + i * 20)
                wait(5)
            }
            verify(ShellState.ccProgress > 0.5)
            compare(ShellState.activeGesture, "controlcenter")
            mouseRelease(root, 340, 210)
            verify(ShellState.ccOpen)
            compare(ShellState.activeGesture, "")
            tryVerify(function () { return cc.shown === 1 && !cc.animating })
        }
        function test_noPullWhileNotificationCenterOpen() {
            ShellState.ncOpen = true
            mousePress(root, 340, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 340, 10 + i * 20)
                wait(5)
            }
            mouseRelease(root, 340, 210)
            verify(!ShellState.ccOpen)
            ShellState.ncOpen = false
        }
        function test_noPullWhilePowerMenuOpen() {
            ShellState.powerMenuOpen = true
            mousePress(root, 340, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 340, 10 + i * 20)
                wait(5)
            }
            mouseRelease(root, 340, 210)
            verify(!ShellState.ccOpen)
            ShellState.powerMenuOpen = false
        }
        function test_swipeUpDoesNotCloseWhilePowerMenuOpen() {
            openCC()
            ShellState.powerMenuOpen = true
            mousePress(root, 200, 600)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 200, 600 - i * 50)
                wait(5)
            }
            mouseRelease(root, 200, 100)
            verify(ShellState.ccOpen)
            ShellState.powerMenuOpen = false
        }
        function test_pullFromTopLeftIgnored() {
            mousePress(root, 40, 10)
            for (var i = 1; i <= 10; ++i) {
                mouseMove(root, 40, 10 + i * 20)
                wait(5)
            }
            mouseRelease(root, 40, 210)
            verify(!ShellState.ccOpen)
        }
        function test_tapClosesWhenOpen() {
            ShellState.ccOpen = true
            mouseClick(root, 196, 800)
            verify(!ShellState.ccOpen)
        }
        function test_followsFingerAndBlurGrowsWithProgress() {
            mousePress(root, 340, 10)
            mouseMove(root, 340, 40); wait(20)
            mouseMove(root, 340, 70); wait(20)
            var a = cc.shown
            mouseMove(root, 340, 130); wait(20)
            mouseMove(root, 340, 160); wait(20)
            var b = cc.shown
            verify(a > 0 && b > a, "shown grows with the finger: " + a + " -> " + b)
            // 1:1: progress is distance / travel
            fuzzyCompare(ShellState.ccProgress, 150 / cc.travel, 0.1)
            var veil = findChild(cc, "ccOverlay")
            verify(veil.visible)
            mouseRelease(root, 340, 160)
        }
        // Performance guard: the sheet is never rendered through a full-screen layer
        // (mid-gesture, overshoot or at rest).
        function test_sheetHasNoOffscreenLayer() {
            var content = findChild(cc, "ccContent")
            mousePress(root, 340, 10)
            for (var y = 40; y <= 700; y += 60) {
                mouseMove(root, 340, y); wait(20)
                verify(!content.layer.enabled, "no layer at shown " + cc.shown)
            }
            mouseRelease(root, 340, 700)
            tryVerify(function () { return Math.abs(cc.shown - 1) < 0.01 }, 3000)
            verify(!content.layer.enabled)
        }
        function test_shortSlowPullSpringsBack() {
            mousePress(root, 340, 10)
            for (var i = 1; i <= 5; ++i) {
                mouseMove(root, 340, 10 + i * 6)
                wait(30)
            }
            wait(150) // finger rests: no flick
            mouseRelease(root, 340, 40)
            verify(!ShellState.ccOpen)
            compare(ShellState.ccProgress, 0)
            tryVerify(function () { return cc.shown === 0 })
        }
        function test_swipeUpCloses() {
            openCC()
            drag(300, 600, 300, 12)
            mouseRelease(root, 300, 300)
            verify(!ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 0 })
        }
        function test_smallSwipeUpStaysOpen() {
            openCC()
            drag(300, 600, 570, 6, 30)
            wait(120)
            mouseRelease(root, 300, 570)
            verify(ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 1 })
        }
        function test_dragDownRubberBands() {
            openCC()
            drag(300, 600, 840, 12)
            verify(cc.overshoot > 0, "overshoots while pulled down")
            verify(cc.overshoot < 0.7, "but not 1:1: " + cc.overshoot)
            mouseRelease(root, 300, 840)
            verify(ShellState.ccOpen)
            tryVerify(function () { return cc.overshoot < 0.001 && !cc.animating })
        }
        function test_tapOnTileDoesNotClose() {
            openCC()
            tapItem("dndTile")
            verify(ShellState.ccOpen)
        }

        // ------------------------------------------------------------- toggles
        function test_connectivityButtons() {
            openCC()
            var a = Network.airplaneMode
            tapItem("airplaneButton"); compare(Network.airplaneMode, !a)
            var c = Network.cellularEnabled
            tapItem("cellularButton"); compare(Network.cellularEnabled, !c)
            var w = Network.wifiEnabled
            tapItem("wifiButton"); compare(Network.wifiEnabled, !w)
            var b = Bluetooth.enabled
            tapItem("bluetoothButton"); compare(Bluetooth.enabled, !b)
            verify(ShellState.ccOpen)
        }
        function test_airplaneCascadesAndRestores() {
            openCC()
            Network.airplaneMode = false
            Network.wifiEnabled = true; Bluetooth.enabled = true
            tapItem("airplaneButton")
            compare(Network.airplaneMode, true)
            compare(Network.wifiEnabled, false)
            compare(Bluetooth.enabled, false)
            // the user may re-enable wifi while airplane is on
            tapItem("wifiButton"); compare(Network.wifiEnabled, true)
            tapItem("airplaneButton")
            compare(Network.airplaneMode, false)
            compare(Network.wifiEnabled, true)
            compare(Bluetooth.enabled, true)
        }
        function test_airplaneKeepsOffRadiosOff() {
            openCC()
            Network.airplaneMode = false
            Network.wifiEnabled = false; Bluetooth.enabled = true
            tapItem("airplaneButton"); tapItem("airplaneButton")
            compare(Network.wifiEnabled, false)
            compare(Bluetooth.enabled, true)
        }
        function test_sliderPressHintWithoutReadout() {
            openCC()
            var s = item("brightnessSlider")
            verify(!findChild(s, "sliderReadout"), "no readout (spec 4.6)")
            var p = center(s)
            mousePress(root, p.x, p.y)
            tryVerify(function () { return s.scale > 1.03 })     // grows toward 1.04 before any drag
            verify(s.scale <= 1.041)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return Math.abs(s.scale - 1) < 0.002 })
        }
        // With a finger, a slider drag whose first update is past 6 pt (one frame of a normal
        // stroke) still moves the slider, both ways, and never closes the panel. The panel's
        // swipe-to-close drag sits in the input shield that grabs the press, so it saw the move
        // first and claimed it; sliders then only followed slow starts.
        function test_touchSliderDragWithBigFirstStep() {
            openCC()
            Audio.muted = false
            Audio.volume = 0.5
            const bright = Display.brightness
            for (const name of ["volumeSlider", "brightnessSlider"]) {
                for (const dir of [1, -1]) {
                    const s = item(name)
                    const p = center(s)
                    const before = name === "volumeSlider" ? Audio.volume : Display.brightness
                    const t = touchEvent(root)
                    t.press(0, root, p.x, p.y).commit()
                    wait(20)
                    for (let i = 1; i <= 4; ++i) {
                        t.move(0, root, p.x, p.y + dir * 12 * i).commit()
                        wait(16)
                    }
                    t.release(0, root, p.x, p.y + dir * 48).commit()
                    const after = name === "volumeSlider" ? Audio.volume : Display.brightness
                    verify(dir > 0 ? after < before - 0.1 : after > before + 0.1,
                           name + " dir " + dir + ": " + before + " -> " + after)
                    verify(ShellState.ccOpen, "the panel stays open")
                    wait(200)
                }
            }
            Display.brightness = bright
        }

        function test_sliderOverDragStretchesAndOneRigidHaptic() {
            openCC()
            Audio.muted = false
            Audio.volume = 0.6
            var s = item("volumeSlider")
            var track = findChild(s, "sliderTrack")
            var p = center(s)
            var n = Haptics.eventCount
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 16; ++i) { mouseMove(root, p.x, p.y - i * 12); wait(5) }
            compare(Audio.volume, 1)
            verify(track.scaleY > 1.01, "stretched past the top: " + track.scaleY)
            verify(track.scaleY <= 1.12)
            verify(s.stretchX < 1)
            // exactly one Rigid haptic on arrival, no detents on the way
            compare(Haptics.eventCount, n + 1)
            compare(Haptics.lastEvent, "impact-rigid")
            mouseRelease(root, p.x, p.y - 192)
            tryVerify(function () { return Math.abs(track.scaleY - 1) < 0.001 }, 3000)
        }
        function test_sliderNoDetents() {
            openCC()
            Display.brightness = 0.2
            var s = item("brightnessSlider")
            var p = center(s)
            var n = Haptics.eventCount
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 10; ++i) { mouseMove(root, p.x, p.y - i * 8); wait(5) }
            mouseRelease(root, p.x, p.y - 80)
            verify(Display.brightness > 0.6 && Display.brightness < 0.99)
            compare(Haptics.eventCount, n)
        }
        // The fill is the track's pill cut off at the value: at the ends and while
        // over-dragging it never reaches outside the track's rounded shape.
        function fillInsideTrack(s, label) {
            var track = findChild(s, "sliderTrack")
            var fill = findChild(s, "sliderFill")
            verify(fill.clip, label + ": the fill is clipped to its band")
            compare(fill.shapeRadius, track.radius, label + ": fill drawn with the track's radius")
            compare(fill.shapeHeight, track.height, label + ": fill cut from a full-size pill")
            var t = track.mapToItem(root, 0, 0), t2 = track.mapToItem(root, track.width, track.height)
            var f = fill.mapToItem(root, 0, 0), f2 = fill.mapToItem(root, fill.width, fill.height)
            verify(f.x >= t.x - 0.01 && f2.x <= t2.x + 0.01, label + ": fill within the track horizontally")
            verify(f.y >= t.y - 0.01 && f2.y <= t2.y + 0.01,
                   label + ": fill within the track vertically " + f.y + ".." + f2.y + " vs " + t.y + ".." + t2.y)
        }
        // A pixel inside the slider's bounding box but outside its round bottom shows
        // what is behind the slider at low values (a square-cornered fill used to paint
        // it): it matches a pixel in the gap just left of the slider.
        function cornerIsClear(s, label) {
            var img = grabImage(root)
            var k = img.width / root.width
            // 3 pt from the side, 14 pt above the bottom: outside a pill of radius width/2.
            var a = s.mapToItem(root, 3, s.height - 14), b = s.mapToItem(root, -4, s.height - 14)
            var pa = img.pixel(Math.round(a.x * k), Math.round(a.y * k))
            var pb = img.pixel(Math.round(b.x * k), Math.round(b.y * k))
            var d = Math.abs(pa.r - pb.r) + Math.abs(pa.g - pb.g) + Math.abs(pa.b - pb.b)
            verify(d < 0.06, label + ": corner outside the pill shows the background, " + pa + " vs " + pb)
        }
        function test_sliderFillStaysInsidePill() {
            openCC()
            Audio.muted = false
            for (var name of ["brightnessSlider", "volumeSlider"]) {
                var s = item(name)
                for (var v of [0.01, 0.1, 0.5, 0.95, 1]) {
                    if (name === "volumeSlider") Audio.volume = v; else Display.brightness = v
                    var fill = findChild(s, "sliderFill")
                    fuzzyCompare(fill.height, s.value * s.height, 0.01)
                    fillInsideTrack(s, name + " " + v)
                    if (v <= 0.1)
                        cornerIsClear(s, name + " " + v)
                }
            }
            // Over-drag past both ends: the fill keeps to the stretched track.
            var vs = item("volumeSlider")
            var p = center(vs)
            Audio.volume = 0.6
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 16; ++i) { mouseMove(root, p.x, p.y - i * 12); wait(5) }
            verify(findChild(vs, "sliderTrack").scaleY > 1.01)
            fillInsideTrack(vs, "stretched up")
            mouseRelease(root, p.x, p.y - 192)
            Audio.volume = 0.3
            mousePress(root, p.x, p.y)
            for (i = 1; i <= 16; ++i) { mouseMove(root, p.x, p.y + i * 12); wait(5) }
            compare(Audio.volume, 0)
            verify(findChild(vs, "sliderTrack").scaleY > 1.01)
            fillInsideTrack(vs, "stretched down")
            compare(findChild(vs, "sliderFill").visible, false)
            mouseRelease(root, p.x, p.y + 192)
        }
        // A value outside 0..1 from a service never draws past the track.
        function test_sliderFillClampsOutOfRangeValues() {
            var s = createTemporaryQmlObject("import QtQuick; import Tessera.ControlCenter; CCSlider { width: 68; height: 152; radius: 34 }", root)
            verify(s !== null)
            s.value = 1.3
            fillInsideTrack(s, "value 1.3")
            s.value = -0.2
            compare(findChild(s, "sliderFill").height, 0)
            compare(findChild(s, "sliderFill").visible, false)
        }

        function test_longPressExpandsBrightness() {
            openCC()
            var s = item("brightnessSlider")
            var p = center(s)
            mousePress(root, p.x, p.y)
            tryVerify(function () { return cc.expanded }, 2000)
            mouseRelease(root, p.x, p.y)
            compare(cc.expandedSlider, "brightness")
            var ex = item("ccSliderExpanded")
            tryVerify(function () { return ex.visible && !cc.animating }, 3000)
            compare(ex.width, 320); compare(ex.height, 440)
            compare(findChild(ex, "expandedSliderTitle").text, "Brightness")
            var tall = findChild(ex, "expandedSlider")
            compare(tall.width, 112); compare(tall.height, 300)
            // the toggles work
            var dark = ShellState.darkMode
            var t = findChild(ex, "appearanceToggle")
            var tp = t.mapToItem(root, t.width / 2, 28)
            mouseClick(root, tp.x, tp.y)
            compare(ShellState.darkMode, !dark)
            ShellState.darkMode = dark
            // the Auto toggle drives Display.autoBrightness
            var at = findChild(ex, "autoBrightnessToggle")
            verify(at.visible && at.enabled)
            var auto = Display.autoBrightness
            var ap = center(at)
            mouseClick(root, ap.x, ap.y)
            compare(Display.autoBrightness, !auto)
            compare(at.on, !auto)
            mouseClick(root, ap.x, ap.y)
            compare(Display.autoBrightness, auto)
            // dragging the tall slider sets the brightness
            Display.brightness = 0.5
            var c = center(tall)
            mousePress(root, c.x, c.y)
            for (var i = 1; i <= 6; ++i) { mouseMove(root, c.x, c.y + i * 10); wait(5) }
            mouseRelease(root, c.x, c.y + 60)
            fuzzyCompare(Display.brightness, 0.5 - 60 / 300, 0.05)
            // a tap outside the platter collapses
            mouseClick(root, 20, root.height - 40)
            tryVerify(function () { return !cc.expanded && !ex.visible }, 3000)
            verify(ShellState.ccOpen)
        }
        function test_longPressExpandsVolumeWithOutputs() {
            openCC()
            var s = item("volumeSlider")
            var p = center(s)
            mousePress(root, p.x, p.y)
            tryVerify(function () { return cc.expandedSlider === "volume" }, 2000)
            mouseRelease(root, p.x, p.y)
            var ex = item("ccSliderExpanded")
            tryVerify(function () { return ex.visible && !cc.animating }, 3000)
            verify(findChild(ex, "outputList").visible)
            verify(!findChild(ex, "brightnessToggles").visible)
            ShellState.ccOpen = false
            tryVerify(function () { return !ex.visible }, 3000)
        }
        function test_stateTiles() {
            openCC()
            var r = ShellState.rotationLocked
            tapItem("rotationTile"); compare(ShellState.rotationLocked, !r)
            var d = ShellState.doNotDisturb
            tapItem("dndTile"); compare(ShellState.doNotDisturb, !d)
            var n = Display.nightShift
            tapItem("nightShiftTile"); compare(Display.nightShift, !n)
            var l = ShellState.lowPowerMode
            tapItem("lowPowerTile"); compare(ShellState.lowPowerMode, !l)
            var f = Flashlight.on
            tapItem("flashlightTile"); compare(Flashlight.on, !f)
            var dk = ShellState.darkMode
            tapItem("appearanceTile"); compare(ShellState.darkMode, !dk)
            tapItem("appearanceTile"); compare(ShellState.darkMode, dk)
        }
        // ---- grid and page-1 arrangement (spec 4.3 / 4.4, CC-2) on the FP4 (393 pt)
        function test_gridGeometryFp4() {
            openCC()
            function rect(name) {
                var it = item(name)
                var p = it.mapToItem(cc, 0, 0)
                return [Math.round(p.x * 2) / 2, Math.round(p.y * 2) / 2, it.width, it.height]
            }
            // m = (393 - 4 * 68 - 3 * 16) / 2 = 36.5; rows at 100 + 84 r
            var expect = {
                ccConnectivity: [36.5, 100, 152, 152], ccMedia: [204.5, 100, 152, 152],
                rotationTile: [36.5, 268, 68, 68], ringerTile: [120.5, 268, 68, 68],
                brightnessSlider: [204.5, 268, 68, 152], volumeSlider: [288.5, 268, 68, 152],
                dndTile: [36.5, 352, 152, 68],
                flashlightTile: [36.5, 436, 68, 68], timerTile: [120.5, 436, 68, 68],
                calculatorTile: [204.5, 436, 68, 68], cameraTile: [288.5, 436, 68, 68],
                appearanceTile: [36.5, 520, 68, 68], nightShiftTile: [120.5, 520, 68, 68],
                lowPowerTile: [204.5, 520, 68, 68]
            }
            for (var n in expect) {
                var r = rect(n)
                for (var k = 0; k < 4; ++k)
                    fuzzyCompare(r[k], expect[n][k], 0.01, n + " [" + k + "] " + r + " vs " + expect[n])
            }
        }
        function test_shapes() {
            openCC()
            verify(item("rotationTile").circle)
            verify(item("flashlightTile").circle)
            compare(item("brightnessSlider").radius, 34)     // capsule
            compare(item("ccMedia").radius, 30)
            compare(item("ccConnectivity").radius, 30)
            compare(findChild(item("dndTile"), "wideToggleFill").radius, 34)
        }
        function test_ringerTogglesSilentMode() {
            openCC()
            var was = Audio.silentMode
            Audio.silentMode = false
            verify(!item("ringerSlash").visible)
            tapItem("ringerTile")
            verify(Audio.silentMode)
            verify(item("ringerTile").active)
            verify(item("ringerSlash").visible)
            tapItem("ringerTile")
            verify(!Audio.silentMode)
            Audio.silentMode = was
        }
        function test_dndWideToggleTitleAndValue() {
            openCC()
            ShellState.doNotDisturb = false
            var t = item("dndTile")
            compare(findChild(t, "wideToggleTitle").text, "Do Not Disturb")
            compare(findChild(t, "wideToggleValue").text, "Off")
            tapItem("dndTile")
            verify(ShellState.doNotDisturb)
            compare(findChild(t, "wideToggleValue").text, "On")
            tryCompare(findChild(t, "wideToggleFill"), "color", Theme.tileOn)   // 0.15 s cross-fade
        }
        function test_onStateIsWhiteWithTintedGlyph() {
            openCC()
            ShellState.rotationLocked = true
            var t = item("rotationTile")
            compare(t.activeColor, Theme.tileOn)
            compare(t.activeGlyph, Theme.red)
            ShellState.rotationLocked = false
        }
        function test_lockedAppControlsKeepTheirCells() {
            openCC()
            var camX = item("cameraTile").x
            var flashX = item("flashlightTile").x
            ShellState.locked = true
            verify(!item("timerTile").visible)
            compare(item("flashlightTile").x, flashX)
            compare(item("cameraTile").x, camX)
            ShellState.locked = false
        }

        // Settings and Control Center edit the same shell.conf: each sees the other's change live, and a
        // toggle here lands in the file (so Settings shows the truth) without undoing the other keys.
        function test_tilesFollowAndFeedBackToSettingsFile() {
            verify(ExternalSettings.begin())
            openCC()
            // Settings turns Do Not Disturb and Low Power Mode on: the tiles light up.
            ExternalSettings.writeShellConf("doNotDisturb", true)
            ExternalSettings.writeShellConf("lowPowerMode", true)
            tryVerify(function () { return item("dndTile").active && item("lowPowerTile").active }, 3000 * Session.timeoutScale)
            // A Control Center tap turns Do Not Disturb off: the file says so, Low Power Mode stays.
            tapItem("dndTile")
            compare(ShellState.doNotDisturb, false)
            tryVerify(function () { return String(ExternalSettings.readShellConf("doNotDisturb")) === "false" }, 3000 * Session.timeoutScale)
            compare(String(ExternalSettings.readShellConf("lowPowerMode")), "true")
            compare(ShellState.lowPowerMode, true)
            // Dark mode, rotation lock: shell -> file, and Settings -> tile.
            tapItem("appearanceTile")
            tryVerify(function () { return String(ExternalSettings.readShellConf("darkMode")) === "true" }, 3000 * Session.timeoutScale)
            tapItem("rotationTile")
            tryVerify(function () { return String(ExternalSettings.readShellConf("rotationLocked")) === "true" }, 3000 * Session.timeoutScale)
            ExternalSettings.writeShellConf("darkMode", false)
            tryVerify(function () { return !item("appearanceTile").active }, 3000 * Session.timeoutScale)
            ExternalSettings.end()
        }
        function test_tileGivesSelectionHaptic() {
            openCC()
            var n = Haptics.eventCount
            tapItem("dndTile")
            verify(Haptics.eventCount > n)
        }
        function test_tilePressScales() {
            openCC()
            var t = item("dndTile")
            var p = center(t)
            mousePress(root, p.x, p.y)
            tryVerify(function () { return t.scale < 0.95 })
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return t.scale > 0.99 })
        }
        function test_mediaControls() {
            openCC()
            var playing = Media.playing
            tapItem("mediaPlayPause")
            compare(Media.playing, !playing)
            verify(ShellState.ccOpen)
        }

        // ---- opening choreography (spec 4.2, CC-4)
        function test_rowsRevealWithAStagger() {
            cc._track(0.3)          // finger at 30 % of the pull (same path as the drag)
            compare(cc.shown, 0.3)
            var top = item("ccMedia"), row3 = item("dndTile"), row4 = item("flashlightTile")
            verify(top.opacity > row3.opacity, top.opacity + " > " + row3.opacity)
            verify(row3.opacity > row4.opacity || row4.opacity === 0)
            verify(cc.rowScale(0) > cc.rowScale(3))
            verify(cc.rowShift(0) > cc.rowShift(3))       // lower rows start further up
            // status row waits until p 0.3
            compare(item("ccStatusRow").opacity, 0)
            cc._track(0.55)
            verify(item("ccStatusRow").opacity > 0.4)
            cc._track(0)
        }
        function test_rowsSettleFullyOpen() {
            openCC()
            for (var r = 0; r <= 4; ++r) {
                compare(cc.rowOpacity(r), 1)
                compare(cc.rowScale(r), 1)
                compare(cc.rowShift(r), 0)
            }
            compare(item("ccContent").scale, 1)
        }
        function test_reduceMotionCrossFadesOnly() {
            ShellState.reduceMotion = true
            cc._track(0.3)          // finger at 30 % of the pull (same path as the drag)
            compare(cc.shown, 0.3)
            compare(cc.rowScale(3), 1)
            compare(cc.rowShift(3), 0)
            verify(item("ccMedia").opacity > 0 && item("ccMedia").opacity < 1)
            cc._track(0)
            ShellState.reduceMotion = false
        }
        function test_connectivityPressHintAndCancel() {
            openCC()
            var m = item("ccConnectivity")
            var p = m.mapToItem(root, m.width / 2, 6)       // module background, between buttons
            mousePress(root, p.x, p.y)
            tryVerify(function () { return m.scale > 1.05 })
            // 6 % hint; the press spring (damping 0.75) overshoots by ~3 % of that, so a poll that
            // lands on the overshoot under load reads up to ~1.0617.
            verify(m.scale <= 1.064, "scale " + m.scale)
            mouseMove(root, p.x, p.y + 4)
            verify(m.scale > 1.04, "small movement keeps the hint")
            mouseMove(root, p.x, p.y + 16)
            tryVerify(function () { return m.scale < 1.01 }, 1000, "10 pt movement cancels the hint")
            mouseRelease(root, p.x, p.y + 16)
            verify(!cc.expanded)
        }

        // ---- media module (spec 4.7, CC-6)
        function test_mediaNotPlayingIsInert() {
            openCC()
            var had = Media.hasPlayer
            var playing = Media.playing
            Media.hasPlayer = false
            compare(item("mediaTitle").text, "Not Playing")
            verify(!item("mediaArtist").visible || item("mediaArtist").text === "")
            var tr = item("mediaTransport")
            fuzzyCompare(tr.opacity, 0.3, 0.001)
            verify(!tr.enabled)
            tapItem("mediaPlayPause")
            compare(Media.playing, playing, "transport is inert")
            Media.hasPlayer = had
            compare(item("mediaTitle").text, Media.title)
            verify(tr.enabled)
            compare(tr.opacity, 1)
        }
        function test_mediaLayout() {
            openCC()
            Media.hasPlayer = true
            var m = item("ccMedia")
            var art = item("ccMediaArtBox")
            compare(art.width, 48); compare(art.radius, 10)
            compare(art.x, 16); compare(art.y, 16)
            // title under the artwork
            var t = item("mediaTitleBox")
            verify(t.mapToItem(m, 0, 0).y >= art.y + art.height)
            // transport evenly spread across the padded width, 18 pt above the bottom
            var prev = item("mediaPrevious"), play = item("mediaPlayPause"), next = item("mediaNext")
            var pc = prev.mapToItem(m, prev.width / 2, 0).x, mc = play.mapToItem(m, play.width / 2, 0).x
            var nc = next.mapToItem(m, next.width / 2, 0).x
            fuzzyCompare(mc - pc, nc - mc, 0.5)
            fuzzyCompare(mc, m.width / 2, 0.5)
            var glyphBottom = play.mapToItem(m, 0, play.height / 2).y + 14
            fuzzyCompare(m.height - glyphBottom, 18, 0.5)
        }

        // ------------------------------------------------------------- sliders
        function test_brightnessSliderDragsAnywhere() {
            openCC()
            Display.brightness = 0.3
            var s = item("brightnessSlider")
            var p = center(s)
            // press near the top, drag up: relative, not a jump
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 8; ++i) { mouseMove(root, p.x, p.y - i * 10); wait(5) }
            mouseRelease(root, p.x, p.y - 80)
            fuzzyCompare(Display.brightness, 0.3 + 80 / s.height, 0.08)
            verify(ShellState.ccOpen, "slider drag must not close the panel")
            // down past the bottom clamps
            mousePress(root, p.x, p.y)
            for (i = 1; i <= 12; ++i) { mouseMove(root, p.x, p.y + i * 30); wait(5) }
            mouseRelease(root, p.x, p.y + 360)
            verify(Display.brightness <= 0.02)
            verify(ShellState.ccOpen)
        }
        function test_volumeSliderAndIcon() {
            openCC()
            Audio.muted = false
            Audio.volume = 0.1
            var s = item("volumeSlider")
            var icon = findChild(s, "sliderIcon")
            compare(icon.name, "audio-volume-low-symbolic")
            var p = center(s)
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 12; ++i) { mouseMove(root, p.x, p.y - i * 14); wait(5) }
            mouseRelease(root, p.x, p.y - 168)
            verify(Audio.volume > 0.9)
            compare(icon.name, "audio-volume-high-symbolic")
        }
        function test_sliderHapticAtEnd() {
            openCC()
            Audio.volume = 0.9
            var s = item("volumeSlider")
            var p = center(s)
            var n = Haptics.eventCount
            mousePress(root, p.x, p.y)
            for (var i = 1; i <= 10; ++i) { mouseMove(root, p.x, p.y - i * 12); wait(5) }
            mouseRelease(root, p.x, p.y - 120)
            verify(Audio.volume === 1)
            verify(Haptics.eventCount > n)
        }

        // ------------------------------------------------------------- app tiles
        function test_appTilesLaunch() {
            openCC()
            AppWindowModel.closeAll()
            tapItem("calculatorTile")
            compare(ShellState.launchingAppId, "org.tessera.mock.calculator")
            verify(!ShellState.ccOpen)
            AppWindowModel.closeAll()
        }
        function test_appTilesHiddenWhenLocked() {
            ShellState.locked = true
            openCC()
            verify(!item("timerTile").visible)
            verify(!item("calculatorTile").visible)
            verify(!item("cameraTile").visible)
            verify(item("flashlightTile").visible)
            verify(item("lowPowerTile").visible)
            ShellState.locked = false
            verify(item("cameraTile").visible)
        }
        function test_worksOnLockScreen() {
            ShellState.locked = true
            mousePress(root, 340, 10)
            for (var i = 1; i <= 10; ++i) { mouseMove(root, 340, 10 + i * 20); wait(5) }
            mouseRelease(root, 340, 210)
            verify(ShellState.ccOpen)
            tryVerify(function () { return cc.shown === 1 })
        }

        // ------------------------------------------------------------- expansion
        function expandConnectivity() {
            var p = center(item("wifiButton"))
            mousePress(root, p.x, p.y)
            wait(650)
            mouseRelease(root, p.x, p.y)
            tryVerify(function () { return cc.expanded && !cc.animating })
        }
        function test_longPressExpandsWithoutToggling() {
            openCC()
            var w = Network.wifiEnabled
            expandConnectivity()
            compare(Network.wifiEnabled, w)
            var e = item("ccExpanded")
            verify(e.visible)
            fuzzyCompare(e.contentOpacity, 1, 0.01)
            verify(!item("ccConnectivity").enabled)
        }
        function test_expandedListsAndTapOutside() {
            openCC()
            expandConnectivity()
            tapItem("expWifi") // label area opens the list
            compare(item("ccExpanded").page, "wifi")
            var list = item("expandedListView")
            compare(list.count, Network.accessPoints.length)
            // tap the second network
            Network.wifiEnabled = true
            list.positionViewAtBeginning()
            tapItem("expBack")
            compare(item("ccExpanded").page, "main")
            tapItem("expBluetooth")
            compare(item("ccExpanded").page, "bluetooth")
            compare(list.count, Bluetooth.devices.length)
            tapItem("expBack")
            // toggles inside the zoomed module
            var h = Network.hotspotEnabled
            tapItem("expHotspot")
            compare(Network.hotspotEnabled, !h)
            // outside tap collapses first, then closes
            mouseClick(root, 196, 800)
            verify(ShellState.ccOpen)
            tryVerify(function () { return !cc.expanded && !cc.animating })
            verify(!item("ccExpanded").visible)
            mouseClick(root, 196, 800)
            verify(!ShellState.ccOpen)
        }
        function test_closingCollapsesExpansion() {
            openCC()
            expandConnectivity()
            ShellState.ccOpen = false
            verify(!cc.expanded)
        }
        function test_overlayBlocksInputToLowerLayers() {
            openCC()
            below.taps = 0; below.drags = 0
            mouseClick(root, 196, 800)   // empty space: closes, must not tap below
            tryVerify(function () { return !ShellState.ccOpen })
            compare(below.taps, 0)
            openCC()
            mousePress(root, 350, 760)
            mouseMove(root, 250, 765); mouseMove(root, 150, 768); mouseMove(root, 40, 770)
            mouseRelease(root, 40, 770)
            compare(below.drags, 0)
            compare(below.taps, 0)
        }

        // ------------------------------------------------------------- glyphs
        // Regression guard: every tile and slider glyph loads and draws something
        // (module SVGs once rendered empty when the icon provider rejected qrc paths).
        function inked(it) {
            var img = grabImage(it)
            for (var y = 0; y < img.height; y += 2) {
                for (var x = 0; x < img.width; x += 2) {
                    if (img.pixel(x, y).a > 0.3)
                        return true
                }
            }
            return false
        }
        function test_everyGlyphLoads() {
            openCC()
            var names = ["rotationTile", "dndTile", "appearanceTile", "nightShiftTile", "flashlightTile",
                         "timerTile", "calculatorTile", "cameraTile", "lowPowerTile",
                         "brightnessSlider", "volumeSlider"]
            for (var i = 0; i < names.length; ++i) {
                var g = findChild(item(names[i]), "glyphImage")
                verify(g !== null, names[i] + " has a glyph image")
                tryCompare(g, "status", Image.Ready, 2000)
                verify(g.parent.name.length > 0, names[i] + " names a glyph")
                if (g.parent.bundled)
                    verify(inked(g), names[i] + " glyph " + g.parent.name + " is drawn")
            }
        }

        // ---- CC status row and chrome row (spec 4.3, CC-3)
        function test_statusRowShowsRotationLockAndBattery() {
            openCC()
            var row = item("ccStatusRow")
            verify(row.visible)
            verify(row.height === 44)
            var rl = item("rotationLockIndicator")
            ShellState.rotationLocked = false
            verify(!rl.visible)
            ShellState.rotationLocked = true
            verify(rl.visible)
            ShellState.doNotDisturb = true
            verify(item("ccDndIndicator").visible)
            var level = Battery.level
            Battery.level = 0.64
            compare(item("ccBatteryPercent").text, "64%")
            Battery.level = level
            // right ear stays inside the screen with the edge inset
            var right = item("ccStatusRight")
            var p = right.mapToItem(cc, 0, 0)
            verify(p.x + right.width <= cc.width - 23.5, p.x + right.width)
        }
        function test_statusRowCarrierAndAirplane() {
            openCC()
            var row = item("ccStatusRow")
            var oldCarrier = row.carrier, oldSim = row.simPresent, oldAvail = row.telephonyAvailable
            row.telephonyAvailable = true
            row.simPresent = true
            row.carrier = ""
            compare(item("ccCarrier").text, "Mobile")
            row.carrier = "Netz"
            compare(item("ccCarrier").text, "Netz")
            row.simPresent = false
            compare(item("ccCarrier").text, "No SIM")
            verify(!item("ccSignalBars").visible)
            Network.airplaneMode = true
            verify(item("ccAirplane").visible)
            verify(!item("ccCarrier").visible)
            row.carrier = oldCarrier; row.simPresent = oldSim; row.telephonyAvailable = oldAvail
        }
        function test_alarmIndicatorAndHiddenPowerButton() {
            openCC()
            verify(!item("alarmIndicator").visible)
            cc.alarmSet = true
            verify(item("alarmIndicator").visible)
            cc.alarmSet = false
            // hidden until controlcenter may open the power sheet (core-request)
            verify(!item("ccPowerButton").visible)
            cc.powerButtonEnabled = true
            var fired = 0
            var f = function () { ++fired }
            cc.powerRequested.connect(f)
            tryVerify(function () { return item("ccPowerButton").visible })
            var b = item("ccPowerButton")
            var c = b.mapToItem(cc, b.width / 2, b.height / 2)
            mouseClick(cc, c.x, c.y)
            compare(fired, 1)
            cc.powerRequested.disconnect(f)
            cc.powerButtonEnabled = false
        }

        // MPRIS art is a URI: a percent-escaped file path must still load (the
        // safe image provider takes a plain path), and odd schemes are dropped.
        function test_mediaArtFromEscapedFileUrl() {
            const img = findChild(cc, "ccMediaArt")
            verify(img)
            const url = Qt.resolvedUrl("../screens/cc-dark.png").toString()
            const i = url.lastIndexOf("cc-dark.png")
            Media.artUrl = url.substring(0, i) + "%63c-dark.png"   // %63 = "c"
            tryCompare(img, "status", Image.Ready, 5000)
            Media.artUrl = "file:///nonexistent/%E0%A4%A.png"      // malformed escape
            tryCompare(img, "source", "", 1000)
            Media.artUrl = "data:image/png;base64,AAAA"
            compare(img.source.toString(), "")
        }
    }
}
