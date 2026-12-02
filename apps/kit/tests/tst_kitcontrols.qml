import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitControls"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.darkOverride = -1
        KitSettings.clearOverrides()
        KitHaptics.reset()
    }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    // ------------------------------------------------------------------ theme
    function test_themeFollowsSettings() {
        KitSettings.darkOverride = 0
        compare(KitTheme.dark, false)
        compare(KitTheme.label.toString(), "#000000")
        compare(KitTheme.groupedBackground.toString(), "#f2f2f7")
        KitSettings.darkOverride = 1
        compare(KitTheme.dark, true)
        compare(KitTheme.label.toString(), "#ffffff")
        compare(KitTheme.background.toString(), "#000000")
        KitSettings.darkOverride = -1
    }

    // The colour block is shared verbatim with the shell's Theme (ctest kit.token_sync): elevated
    // backgrounds, bg() by name and level, and the accent from Settings > Display > Accent.
    function test_sharedColourTokens() {
        KitSettings.darkOverride = 1
        compare(KitTheme.bg("secondaryGrouped", false).toString(), "#1c1c1e")
        compare(KitTheme.bg("secondaryGroupedBackground", true).toString(), "#2c2c2e")
        compare(KitTheme.bg("nonsense", false), KitTheme.background)
        compare(KitTheme.elevated.background.toString(), "#1c1c1e")
        KitSettings.darkOverride = 0
        compare(KitTheme.bg("grouped", true), KitTheme.groupedBackground)     // light: elevated = base
        compare(KitTheme.accent, KitTheme.blue)
        compare(KitTheme.link, KitTheme.blue)
        KitSettings.setOverride("appearance.accent", "pink")
        compare(KitSettings.accent, "pink")
        compare(KitTheme.accent, KitTheme.pink)
        compare(KitTheme.link, KitTheme.pink)
        KitSettings.setOverride("appearance.accent", "chartreuse")             // unknown: blue
        compare(KitTheme.accent, KitTheme.blue)
        KitSettings.clearOverrides()
        compare(KitSettings.accent, "blue")
        // Bold Text raises the weight one step, also below Normal.
        KitSettings.setOverride("accessibility.boldText", true)
        compare(KitTheme.weight(Font.Light), Font.Light + 100)
        compare(KitTheme.weight(Font.Normal), Font.DemiBold)
        KitSettings.clearOverrides()
        KitSettings.darkOverride = -1
    }

    function test_motionPresetsMatchSpringBehaviour() {
        verify(KitMotion.snappy.response < KitMotion.smooth.response)
        compare(KitMotion.smooth.dampingFraction, 1.0)
        compare(KitMotion.map(5, 0, 10, 0, 100), 50)
        compare(KitMotion.clamp(5, 0, 1), 1)
    }

    function test_motionPresetsExist() {
        const names = ["press", "thumb", "lens", "segment", "popIn", "popOut", "present",
                       "sheetRelease", "alertIn", "wheelSnap", "progress"]
        for (const n of names) {
            const p = KitMotion[n]
            verify(p !== undefined, n)
            verify(p.response > 0 && p.response < 1, n + " response")
            verify(p.dampingFraction > 0 && p.dampingFraction <= 1, n + " damping")
        }
        compare(KitMotion.present.dampingFraction, 1.0)       // tap-started motion: no bounce
        verify(KitMotion.thumb.dampingFraction < 1)           // gesture continuation may bounce
        compare(KitTheme.minHit, 44)
        compare(KitTheme.hysteresis, 10)
        verify(KitTheme.panelRadius > 0 && KitTheme.alertRadius > KitTheme.panelRadius)
        compare(KitTheme.controlFill, KitTheme.secondaryFill)
    }

    // ------------------------------------------------------------------ spring
    Component { id: springComp; KitSpring { } }
    function test_springSettlesWithOvershootForBouncy() {
        const s = createTemporaryObject(springComp, tc, { preset: KitMotion.bouncy })
        s.snapTo(0)
        s.animateTo(100, 0)
        let peak = 0
        for (let i = 0; i < 400; ++i) {
            s.advance(1 / 120)
            peak = Math.max(peak, s.value)
        }
        compare(s.value, 100)
        verify(peak > 100, "bouncy overshoots")
        const crit = createTemporaryObject(springComp, tc, { preset: KitMotion.smooth })
        crit.snapTo(0)
        crit.animateTo(100, 0)
        peak = 0
        for (let i = 0; i < 400; ++i) {
            crit.advance(1 / 120)
            peak = Math.max(peak, crit.value)
        }
        verify(peak <= 100.01, "smooth does not overshoot")
        compare(crit.value, 100)
    }

    // ------------------------------------------------------------------ toggle
    Component { id: toggleComp; Toggle { } }
    function test_toggleTapAndDrag() {
        const t = createTemporaryObject(toggleComp, tc, { x: 20, y: 20 })
        let toggled = 0
        t.toggled.connect(() => toggled++)
        compare(t.checked, false)
        mouseClick(t)
        compare(t.checked, true)
        compare(toggled, 1)
        compare(KitHaptics.lastEvent, "impact-light")
        wait(400)
        // drag the knob to the left: ends up off
        mousePress(t, 45, 14)
        mouseMove(t, 30, 14, 30)
        mouseMove(t, 12, 14, 30)
        mouseMove(t, 2, 14, 30)
        mouseMove(t, 2, 14, 150)
        mouseRelease(t, 2, 14)
        compare(t.checked, false)
        compare(toggled, 2)
        t.enabled = false
        mouseClick(t)
        compare(t.checked, false)
    }

    function test_toggleMetrics() {
        const t = createTemporaryObject(toggleComp, tc, { x: 20, y: 20 })
        compare(t.width, 64)
        compare(t.height, 28)
        const k = find(t, "toggleKnob")
        compare(k.width, 39)
        compare(k.height, 24)
        compare(k.x, 2)
        t.checked = true                        // programmatic: animates, silent
        tryCompare(k, "x", 23, 2000)
        compare(KitHaptics.eventCount, 0)
    }
    function test_toggleFlickProjects() {
        const t = createTemporaryObject(toggleComp, tc, { x: 20, y: 20 })
        let toggled = 0
        t.toggled.connect(() => toggled++)
        // drag the knob past the middle, then flick it back: it is released on the "on" half but
        // the projected position (velocity) is on the "off" half, so it stays off
        mousePress(t, 20, 14)
        mouseMove(t, 28, 14, 30)
        mouseMove(t, 34, 14, 30)
        mouseMove(t, 38, 14, 30)
        mouseMove(t, 38, 14, 150)
        mouseMove(t, 35, 14, 8)
        mouseMove(t, 32, 14, 8)
        const k = find(t, "toggleKnob")
        verify(k.x > 2 + 21 / 2, "released on the on half: " + k.x)
        mouseRelease(t, 32, 14, Qt.LeftButton, Qt.NoModifier, 4)
        compare(t.checked, false)
        compare(toggled, 0)
        tryCompare(k, "x", 2, 2000)
        // and the other way round: a quick short push from the off half flips it on
        mousePress(t, 20, 14)
        mouseMove(t, 32, 14, 30)
        mouseMove(t, 24, 14, 30)
        mouseMove(t, 24, 14, 150)
        mouseMove(t, 27, 14, 8)
        mouseMove(t, 30, 14, 8)
        verify(k.x < 2 + 21 / 2, "released on the off half: " + k.x)
        mouseRelease(t, 30, 14, Qt.LeftButton, Qt.NoModifier, 4)
        compare(t.checked, true)
        compare(toggled, 1)
    }
    Component {
        id: toggleListComp
        Flickable {
            width: 300
            height: 300
            contentHeight: 1000
            property alias toggle: tg
            Toggle { id: tg; x: 100; y: 100 }
        }
    }
    function test_toggleVerticalDragDoesNotToggle() {
        const f = createTemporaryObject(toggleListComp, tc)
        mousePress(f, 120, 114)
        for (let i = 1; i <= 8; ++i)
            mouseMove(f, 121, 114 - 12 * i, 16)
        mouseRelease(f, 121, 114 - 96)
        compare(f.toggle.checked, false)
        verify(f.contentY > 20, "the list scrolled: " + f.contentY)
        compare(KitHaptics.eventCount, 0)
    }
    function test_toggleHapticLight() {
        const t = createTemporaryObject(toggleComp, tc, { x: 20, y: 20 })
        mouseClick(t)
        compare(KitHaptics.lastEvent, "impact-light")
        compare(KitHaptics.eventCount, 1)
        // a drag that ends on the side it started: no change, no haptic
        wait(400)
        mousePress(t, 45, 14)
        mouseMove(t, 40, 14, 30)
        mouseMove(t, 30, 14, 30)
        mouseMove(t, 40, 14, 30)
        mouseMove(t, 45, 14, 150)
        mouseRelease(t, 45, 14)
        verify(t.checked)
        compare(KitHaptics.eventCount, 1)
    }

    // ------------------------------------------------------------------ segmented
    Component { id: seg4Comp; SegmentedControl { model: ["Day", "Week", "Month", "Year"]; width: 300; currentIndex: 1 } }
    function segCentre(s, i) { return find(s, "segment" + i).x + find(s, "segment" + i).width / 2 }
    function test_segmentedDragThumb() {
        const s = createTemporaryObject(seg4Comp, tc, { x: 40, y: 100 })
        wait(50)
        let got = []
        s.activated.connect((i) => got.push(i))
        const x0 = segCentre(s, 1), x1 = segCentre(s, 3)
        mousePress(s, x0, 16)
        wait(50)
        verify(find(s, "segmentThumb").scale < 1, "picked up")
        for (let i = 1; i <= 10; ++i)
            mouseMove(s, x0 + (x1 - x0) * i / 10, 16, 25)
        compare(s.currentIndex, 1)              // commits on release only
        mouseRelease(s, x1, 16)
        compare(s.currentIndex, 3)
        compare(got, [3])
        compare(KitHaptics.eventCount, 2)       // one tick per segment crossed
        tryVerify(() => Math.abs(find(s, "segmentThumb").x - find(s, "segment3").x) < 1, 3000)
        tryVerify(() => Math.abs(find(s, "segmentThumb").scale - 1) < 0.01, 3000)
    }
    function test_segmentedDragFromUnselectedSelectsTarget() {
        const s = createTemporaryObject(seg4Comp, tc, { x: 40, y: 100 })
        wait(50)
        let got = []
        s.activated.connect((i) => got.push(i))
        const x0 = segCentre(s, 2), x1 = segCentre(s, 3)
        mousePress(s, x0, 16)
        for (let i = 1; i <= 6; ++i)
            mouseMove(s, x0 + (x1 - x0) * i / 6, 16, 20)
        compare(s.currentIndex, 1)              // the thumb does not follow
        mouseRelease(s, x1, 16)
        compare(s.currentIndex, 3)
        compare(got, [3])
        // sliding far away cancels
        mousePress(s, segCentre(s, 0), 16)
        mouseMove(s, segCentre(s, 0), 120, 20)
        mouseMove(s, segCentre(s, 0), 200, 20)
        mouseRelease(s, segCentre(s, 0), 200)
        compare(s.currentIndex, 3)
        compare(got, [3])
    }
    function test_segmentedTapSameSegmentNoSignal() {
        const s = createTemporaryObject(seg4Comp, tc, { x: 40, y: 100 })
        wait(50)
        let n = 0
        s.activated.connect(() => n++)
        mouseClick(find(s, "segment1"))
        compare(n, 0)
        compare(KitHaptics.eventCount, 0)
        // a tap just below the 32 pt visual still hits (44 pt target)
        mouseClick(s, segCentre(s, 2), 32 + 5)
        compare(s.currentIndex, 2)
        compare(n, 1)
        // programmatic: no signal, no haptic
        KitHaptics.reset()
        s.currentIndex = 0
        compare(n, 1)
        compare(KitHaptics.eventCount, 0)
        tryVerify(() => Math.abs(find(s, "segmentThumb").x - 2) < 1, 3000)
    }
    function test_segmentedMomentary() {
        const s = createTemporaryObject(seg4Comp, tc, { x: 40, y: 100, momentary: true })
        wait(50)
        let got = []
        s.activated.connect((i) => got.push(i))
        verify(!find(s, "segmentThumb").visible)
        mouseClick(find(s, "segment1"))
        mouseClick(find(s, "segment1"))
        compare(got, [1, 1])
    }
    Component { id: segComp; SegmentedControl { model: ["A", "B", "C"]; width: 300 } }
    function test_segmentedSelects() {
        const s = createTemporaryObject(segComp, tc, { y: 20 })
        let got = -1
        s.activated.connect((i) => got = i)
        mouseClick(find(s, "segment2"))
        compare(s.currentIndex, 2)
        compare(got, 2)
        mouseClick(find(s, "segment0"))
        compare(s.currentIndex, 0)
        tryVerify(() => Math.abs(find(s, "segmentThumb").x - 2) < 1, 2000)
    }

    // ------------------------------------------------------------------ slider
    Component { id: sliderComp; Slider { width: 300; from: 0; to: 100 } }
    function test_sliderDragAndStep() {
        const s = createTemporaryObject(sliderComp, tc, { y: 20 })
        let moved = 0
        s.moved.connect(() => moved++)
        mouseClick(s, 14 + (300 - 28) * 0.5, 22)
        verify(Math.abs(s.value - 50) < 1, "value " + s.value)
        verify(moved > 0)
        mousePress(s, 150, 22)
        mouseMove(s, 250, 22)
        mouseMove(s, 400, 22)      // beyond the end clamps
        mouseRelease(s, 400, 22)
        compare(s.value, 100)
        s.stepSize = 25
        mouseClick(s, 14 + (300 - 28) * 0.4, 22)
        compare(s.value, 50)
    }

    Component { id: slider2Comp; Slider { width: 300; from: 0; to: 100; value: 40; jumpToTap: false } }
    function thumbCentre(s) {
        const t = find(s, "sliderThumb")
        return t.x + t.width / 2
    }
    function test_sliderTrackTapDoesNothing() {
        const s = createTemporaryObject(slider2Comp, tc, { y: 20 })
        wait(50)
        let moved = 0
        s.moved.connect(() => moved++)
        mouseClick(s, thumbCentre(s) + 130, 22)
        compare(s.value, 40)
        mousePress(s, 280, 22)
        mouseMove(s, 200, 22, 30)
        mouseRelease(s, 200, 22)
        compare(s.value, 40)
        compare(moved, 0)
    }
    function test_sliderRelativeDrag() {
        const s = createTemporaryObject(slider2Comp, tc, { y: 20, value: 50 })
        wait(50)
        const c0 = thumbCentre(s)
        compare(c0, 150)
        mousePress(s, c0 + 6, 22)
        verify(s.pressed)
        for (let i = 1; i <= 10; ++i)
            mouseMove(s, c0 + 6 + 5 * i, 22, 20)
        verify(Math.abs(thumbCentre(s) - (c0 + 50)) < 1, "thumb at " + thumbCentre(s))
        wait(150)                                    // finger rests: no momentum
        mouseRelease(s, c0 + 56, 22)
        verify(Math.abs(s.value - 50 - 50 / 262 * 100) < 0.5, "value " + s.value)
    }
    Component {
        id: sliderListComp
        Flickable {
            width: 393
            height: 400
            contentHeight: 1200
            property alias slider: sl
            Slider { id: sl; y: 100; x: 40; width: 300; from: 0; to: 100; value: 40; jumpToTap: false }
        }
    }
    function test_sliderVerticalDragScrollsList() {
        const f = createTemporaryObject(sliderListComp, tc)
        wait(50)
        const s = f.slider
        const p = s.mapToItem(f, thumbCentre(s), 22)
        mousePress(f, p.x, p.y)
        for (let i = 1; i <= 10; ++i)
            mouseMove(f, p.x + i, p.y - 15 * i, 20)
        mouseRelease(f, p.x + 10, p.y - 150)
        verify(f.contentY > 50, "list scrolled: " + f.contentY)
        compare(s.value, 40)
    }
    function test_sliderEndHapticAndReleased() {
        const s = createTemporaryObject(slider2Comp, tc, { y: 20, value: 90 })
        wait(50)
        let released = 0
        s.released.connect(() => released++)
        const c0 = thumbCentre(s)
        mousePress(s, c0, 22)
        for (let i = 1; i <= 8; ++i)
            mouseMove(s, c0 + 10 * i, 22, 20)
        compare(s.value, 100)
        compare(KitHaptics.lastEvent, "impact-light")
        compare(KitHaptics.eventCount, 1)            // once per arrival
        wait(120)
        mouseRelease(s, c0 + 80, 22)
        compare(released, 1)
    }
    function test_sliderProgrammaticChangeAnimatesSilently() {
        const s = createTemporaryObject(slider2Comp, tc, { y: 20 })
        wait(50)
        let moved = 0
        s.moved.connect(() => moved++)
        s.value = 100
        verify(thumbCentre(s) < 281 - 5, "animates, does not jump")
        tryVerify(() => Math.abs(thumbCentre(s) - 281) < 0.5, 3000)
        compare(moved, 0)
    }
    function test_sliderMomentumContinues() {
        const s = createTemporaryObject(slider2Comp, tc, { y: 20, value: 20 })
        wait(50)
        const c0 = thumbCentre(s)
        mousePress(s, c0, 22)
        for (let i = 1; i <= 6; ++i)
            mouseMove(s, c0 + 12 * i, 22, 16)
        mouseRelease(s, c0 + 72, 22)
        const atRelease = s.value
        wait(120)
        verify(s.value > atRelease + 1, "keeps moving: " + atRelease + " -> " + s.value)
        wait(1500)
        verify(s.value <= 100 && s.value >= 0)
    }
    Component { id: sliderStepComp; Slider { width: 300; from: 0; to: 10; stepSize: 1; value: 3 } }
    function test_sliderStepTicksDrawn() {
        const s = createTemporaryObject(sliderStepComp, tc, { y: 20 })
        compare(s.tickCount, 11)
        compare(find(s, "sliderTicks").count, 11)
        s.stepSize = 0
        compare(s.tickCount, 0)
        s.ticks = 5
        compare(s.tickCount, 5)
    }
    Component { id: sliderNeutralComp; Slider { width: 300; from: -1; to: 1; neutralValue: 0; value: 0.5 } }
    function test_sliderNeutralFill() {
        const s = createTemporaryObject(sliderNeutralComp, tc, { y: 20 })
        wait(50)
        const fill = find(s, "sliderFill")
        verify(Math.abs(fill.x - 131) < 1, "starts at the neutral centre: " + fill.x)
        s.value = -0.5
        tryVerify(() => Math.abs(fill.x - 65.5) < 1 && Math.abs(fill.x + fill.width - 6 - 131) < 1, 3000)
    }

    // ------------------------------------------------------------------ stepper
    Component { id: step2Comp; Stepper { objectName: "stepper"; from: 0; to: 20; value: 2 } }
    function test_stepperChangesOnPress() {
        const s = createTemporaryObject(step2Comp, tc, { y: 20 })
        let mods = 0, finished = 0
        s.valueModified.connect(() => mods++)
        s.editingFinished.connect(() => finished++)
        mousePress(find(s, "stepperPlus"))
        compare(s.value, 3)
        compare(mods, 1)
        compare(finished, 0)
        mouseRelease(find(s, "stepperPlus"))
        compare(s.value, 3)
        compare(finished, 1)
        compare(KitHaptics.lastEvent, "selection")
    }
    function test_stepperAutorepeat() {
        const s = createTemporaryObject(step2Comp, tc, { y: 20 })
        const plus = find(s, "stepperPlus")
        mousePress(plus)
        wait(1200)
        mouseRelease(plus)
        const v = s.value
        verify(v >= 2 + 8 && v <= 2 + 10, "value " + v)
        wait(300)
        compare(s.value, v)                     // release stops
        // sliding off the segment stops the repeat as well
        mousePress(plus)
        mouseMove(plus, plus.width / 2, 200)
        wait(800)
        mouseRelease(plus, plus.width / 2, 200)
        compare(s.value, v + 1)
    }
    function test_stepperStopsAtLimit() {
        const s = createTemporaryObject(step2Comp, tc, { y: 20, to: 5 })
        const plus = find(s, "stepperPlus")
        mousePress(plus)
        wait(1100)
        mouseRelease(plus)
        compare(s.value, 5)
        KitHaptics.reset()
        let mods = 0
        s.valueModified.connect(() => mods++)
        mouseClick(plus)
        compare(s.value, 5)
        compare(mods, 0)
        compare(KitHaptics.eventCount, 0)
    }
    function test_stepperWrapsAndRealSteps() {
        const s = createTemporaryObject(step2Comp, tc, { y: 20, from: 0, to: 1, step: 0.1, value: 0.9, wraps: true })
        const plus = find(s, "stepperPlus")
        mouseClick(plus)
        compare(s.value, 1)
        mouseClick(plus)
        compare(s.value, 0)                    // wraps to `from`
        mouseClick(find(s, "stepperMinus"))
        compare(s.value, 1)
        mouseClick(find(s, "stepperMinus"))
        compare(s.value, 0.9)
    }
    Component { id: stepComp; Stepper { from: 0; to: 2 } }
    function test_stepperLimits() {
        const s = createTemporaryObject(stepComp, tc, { y: 20 })
        const plus = find(s, "stepperPlus")
        const minus = find(s, "stepperMinus")
        mouseClick(minus)
        compare(s.value, 0)
        mouseClick(plus)
        mouseClick(plus)
        mouseClick(plus)
        compare(s.value, 2)
        mouseClick(minus)
        compare(s.value, 1)
    }

    // ------------------------------------------------------------------ rows
    Component {
        id: sectionComp
        ListSection {
            width: 393
            header: "Header"
            footer: "Footer text"
            ListRow { objectName: "r1"; title: "One"; value: "v"; chevron: true }
            ListRow { objectName: "r2"; title: "Two"; showSwitch: true }
            ListRow { objectName: "r3"; title: "Three"; subtitle: "detail" }
        }
    }
    function test_sectionMarksLastRowAndRowsRespond() {
        const s = createTemporaryObject(sectionComp, tc)
        wait(50)
        verify(!find(s, "r1").isLast)
        verify(find(s, "r1").isFirst)
        verify(find(s, "r3").isLast)
        compare(find(s, "r3").showSeparator, false)
        compare(find(s, "sectionHeader").text, "HEADER")

        let clicked = 0
        find(s, "r1").clicked.connect(() => clicked++)
        mouseClick(find(s, "r1"))
        compare(clicked, 1)

        const sw = find(s, "r2")
        let on = null
        sw.toggled.connect((v) => on = v)
        mouseClick(sw, 40, 20)             // tapping the row body toggles the switch
        compare(sw.checked, true)
        compare(on, true)
        mouseClick(find(sw, "rowSwitch"))   // and so does the switch itself
        compare(sw.checked, false)

        // hiding a row moves the "last" mark
        find(s, "r3").visible = false
        tryVerify(() => find(s, "r2").isLast, 1000)
    }

    Component {
        id: rowSegComp
        ListRow {
            width: 393
            title: "Units"
            SegmentedControl { objectName: "rowSeg"; width: 160; model: ["C", "F"] }
        }
    }
    function test_rowTrailingSegmentedReceivesTap() {
        const r = createTemporaryObject(rowSegComp, tc)
        wait(50)
        let clicked = 0
        r.clicked.connect(() => clicked++)
        const seg = find(r, "rowSeg")
        mouseClick(find(seg, "segment1"))
        compare(seg.currentIndex, 1)
        compare(clicked, 0)
        mouseClick(r, 40, 22)                  // the title still clicks the row
        compare(clicked, 1)
    }
    function test_rowLongPressAt500ms() {
        const r = createTemporaryObject(rowComp, tc)
        let fired = 0
        r.longPressed.connect(() => fired++)
        mousePress(r, 50, 20)
        wait(320)
        compare(fired, 0)
        wait(330)
        compare(fired, 1)
        mouseRelease(r, 50, 20)
    }

    Component { id: rowComp; ListRow { width: 393; title: "Hold me" } }
    function test_rowLongPress() {
        const r = createTemporaryObject(rowComp, tc)
        let pos = null
        r.longPressed.connect((x, y) => pos = Qt.point(x, y))
        mousePress(r, 50, 20)
        wait(900)
        mouseRelease(r, 50, 20)
        verify(pos !== null)
        compare(KitHaptics.lastEvent, "impact-medium")
    }

    // ------------------------------------------------------------------ swipe actions
    Component {
        id: swipeComp
        SwipeActions {
            width: 393
            actions: [{ name: "del", text: "Delete", color: "red" }, { name: "flag", text: "Flag" }]
            ListRow { title: "Row" }
        }
    }
    function test_swipeActionsRevealAndTrigger() {
        const s = createTemporaryObject(swipeComp, tc)
        let name = ""
        s.triggered.connect((n) => name = n)
        // a short swipe opens the buttons
        mousePress(s, 300, 20)
        for (let x = 300; x >= 190; x -= 10)
            mouseMove(s, x, 20)
        mouseRelease(s, 190, 20)
        tryVerify(() => Math.abs(s.revealed - s.maxReveal) < 1, 3000)
        verify(s.opened)
        mouseClick(find(s, "swipeAction_flag"))
        compare(name, "flag")
        tryVerify(() => s.revealed < 1, 3000)
        // a long swipe runs the first action
        name = ""
        mousePress(s, 380, 20)
        for (let x = 380; x >= 20; x -= 12)
            mouseMove(s, x, 20)
        mouseRelease(s, 20, 20)
        compare(name, "del")
    }

    // Motion spec 4.6 / K6: a light impact at each full-swipe threshold crossing, none on release.
    function test_swipeActionsFullSwipeHaptics() {
        const s = createTemporaryObject(swipeComp, tc)
        let name = ""
        s.triggered.connect((n) => name = n)
        KitHaptics.reset()
        mousePress(s, 380, 20)
        for (let x = 380; x >= 140; x -= 12)          // past 55 % of 393
            mouseMove(s, x, 20, 20)
        verify(s.fullSwipeArmed)
        compare(KitHaptics.eventCount, 1)
        compare(KitHaptics.lastEvent, "impact-light")
        for (let x = 140; x <= 300; x += 12)           // back under the threshold
            mouseMove(s, x, 20, 20)
        verify(!s.fullSwipeArmed)
        compare(KitHaptics.eventCount, 2)
        mouseRelease(s, 300, 20)
        compare(KitHaptics.eventCount, 2)
        compare(name, "")
        // Crossing again and releasing past the threshold runs the action without another haptic.
        s.close()
        tryVerify(() => s.revealed < 1, 2000)
        mousePress(s, 380, 20)
        for (let x = 380; x >= 60; x -= 16)
            mouseMove(s, x, 20, 20)
        const before = KitHaptics.eventCount
        mouseRelease(s, 60, 20)
        compare(name, "del")
        compare(KitHaptics.eventCount, before)
    }

    // ------------------------------------------------------------------ search
    Component { id: searchComp; SearchField { width: 360 } }
    function test_searchFieldTypingAndCancel() {
        const s = createTemporaryObject(searchComp, tc, { y: 20 })
        let edited = ""
        let cancelled = 0
        s.textEdited.connect((t) => edited = t)
        s.cancelled.connect(() => cancelled++)
        verify(!s.active)
        mouseClick(s, 100, 18)
        verify(s.active)
        keyClick("h")
        keyClick("i")
        compare(s.text, "hi")
        compare(edited, "hi")
        verify(find(s, "searchClear").visible)
        tryVerify(() => find(s, "searchCancel").visible, 1000)
        mouseClick(find(s, "searchCancel"))
        compare(s.text, "")
        compare(cancelled, 1)
        verify(!s.active)
    }

    // No auto-capitalised first letter ("wifi", not "Wifi") and no predictive text.
    function test_searchFieldDoesNotCapitalise() {
        const s = createTemporaryObject(searchComp, tc, { y: 20 })
        const hints = find(s, "searchInput").inputMethodHints
        verify((hints & Qt.ImhNoAutoUppercase) !== 0)
        verify((hints & Qt.ImhNoPredictiveText) !== 0)
    }

    // A focused search field low in a scrolling page is brought above the keyboard: the window
    // (so the Flickable) shrinks when the keyboard opens, and the field follows the visible area.
    Component {
        id: lowSearchComp
        Flickable {
            id: fl
            width: 360
            height: 600
            contentWidth: width
            contentHeight: 1400
            property alias field: sf
            SearchField { id: sf; objectName: "lowSearch"; x: 0; y: 520; width: 360 }
        }
    }
    function test_searchFieldScrollsAboveTheKeyboard() {
        const fl = createTemporaryObject(lowSearchComp, tc)
        fl.field.forceActiveFocus()
        verify(fl.field.active)
        fl.height = 300                          // the keyboard takes the lower half
        tryVerify(() => fl.contentY + fl.height >= fl.field.y + fl.field.height, 2000)
        verify(fl.field.y >= fl.contentY)
        fl.height = 600                          // keyboard down: no forced scroll back, field stays visible
        wait(50)
        verify(fl.field.y >= fl.contentY && fl.field.y + fl.field.height <= fl.contentY + fl.height)
    }

    // ------------------------------------------------------------------ small things
    Component { id: avatarComp; Avatar { name: "Ada Lovelace" } }
    function test_avatarInitialsAndStableColour() {
        const a = createTemporaryObject(avatarComp, tc)
        compare(a.initials, "AL")
        const b = createTemporaryObject(avatarComp, tc, { name: "Ada Lovelace" })
        compare(a.tint, b.tint)
        a.name = "linus"
        compare(a.initials, "L")
        a.name = ""
        compare(a.initials, "")
    }

    Component { id: badgeComp; Badge { } }
    function test_badge() {
        const b = createTemporaryObject(badgeComp, tc)
        verify(!b.visible)
        b.count = 5
        verify(b.visible)
        compare(b.label, "5")
        b.count = 250
        compare(b.label, "99+")
        b.count = 0
        b.dot = true
        verify(b.visible)
    }

    Component { id: emptyComp; EmptyState { width: 393; height: 400; title: "None"; message: "Nothing"; actionText: "Add" } }
    function test_emptyStateAction() {
        const e = createTemporaryObject(emptyComp, tc)
        let fired = 0
        e.action.connect(() => fired++)
        compare(find(e, "emptyTitle").text, "None")
        mouseClick(find(e, "emptyAction"))
        compare(fired, 1)
    }

    Component { id: btnComp; KitButton { text: "Go" } }
    function test_buttonClickAndDisabled() {
        const b = createTemporaryObject(btnComp, tc, { y: 20 })
        let n = 0
        b.clicked.connect(() => n++)
        mouseClick(b)
        mouseClick(b)               // a fast second tap counts too
        compare(n, 2)
        b.enabled = false
        mouseClick(b)
        compare(n, 2)
    }

    // ------------------------------------------------------------------ disabled controls
    // Item.enabled is the only switch: no Kit control redeclares it (a redeclared `enabled`
    // shadowed Item.enabled on Qt 6.12 and disabled buttons kept taking taps on the device).
    // Disabling the control itself or any parent stops input and dims it.
    Component {
        id: disabledComp
        Column {
            property alias button: button
            property alias nav: nav
            property alias toggle: toggle
            property alias slider: slider
            property alias row: row
            property alias switchRow: switchRow
            property alias segmented: segmented
            property alias stepper: stepper
            width: 393
            spacing: 8
            KitButton { id: button; text: "Go" }
            NavButton { id: nav; text: "Edit" }
            Toggle { id: toggle }
            Slider { id: slider; width: 300; from: 0; to: 100; value: 50 }
            ListRow { id: row; title: "Row"; chevron: true }
            ListRow { id: switchRow; title: "Switch"; showSwitch: true }
            SegmentedControl { id: segmented; model: ["A", "B", "C"]; width: 300 }
            Stepper { id: stepper; from: 0; to: 10; value: 5 }
        }
    }
    function _tapEveryControl(c, counts) {
        mouseClick(c.button)
        mouseClick(c.nav)
        mouseClick(c.toggle)
        mouseDrag(c.slider, 150, c.slider.height / 2, 90, 0)
        mouseClick(c.row)
        mouseClick(c.switchRow, 60, c.switchRow.height / 2)
        mouseClick(find(c.segmented, "segment2"))
        mouseClick(find(c.stepper, "stepperPlus"))
        return counts()
    }
    function test_disabledControlsIgnoreTaps_data() {
        return [{ tag: "control", parent: false }, { tag: "parent", parent: true }]
    }
    function test_disabledControlsIgnoreTaps(data) {
        const c = createTemporaryObject(disabledComp, tc, { y: 10 })
        let clicks = 0
        let toggles = 0
        c.button.clicked.connect(() => clicks++)
        c.nav.clicked.connect(() => clicks++)
        c.row.clicked.connect(() => clicks++)
        c.toggle.toggled.connect(() => toggles++)
        c.switchRow.toggled.connect(() => toggles++)
        const counts = () => ({ clicks: clicks, toggles: toggles, slider: c.slider.value,
                                segment: c.segmented.currentIndex, stepper: c.stepper.value })
        const controls = [c.button, c.nav, c.toggle, c.slider, c.row, c.switchRow, c.segmented, c.stepper]
        if (data.parent)
            c.enabled = false
        else
            for (const k of controls) k.enabled = false
        for (const k of controls) {
            compare(k.enabled, false)
            tryCompare(k, "opacity", 0.4, 1000)    // NavButton fades
        }
        waitForRendering(c)
        let n = _tapEveryControl(c, counts)
        compare(n.clicks, 0)
        compare(n.toggles, 0)
        compare(n.slider, 50)
        compare(n.segment, 0)
        compare(n.stepper, 5)
        verify(!c.toggle.checked)
        verify(!c.switchRow.checked)
        // Enabled again: the same taps land.
        if (data.parent)
            c.enabled = true
        else
            for (const k of controls) k.enabled = true
        tryCompare(c.nav, "opacity", 1, 1000)
        compare(c.button.opacity, 1)
        n = _tapEveryControl(c, counts)
        compare(n.clicks, 3)
        compare(n.toggles, 2)
        verify(n.slider !== 50)
        compare(n.segment, 2)
        compare(n.stepper, 6)
    }

    // Text inputs are FocusScopes: Item.forceActiveFocus() reaches the editor, also again after the
    // editor dropped focus (no QML forceActiveFocus() shadowing the Item method).
    Component { id: focusFieldComp; KitTextField { width: 300; placeholder: "Name" } }
    Component { id: focusAreaComp; KitTextArea { width: 300; height: 120 } }
    Component { id: focusSearchComp; SearchField { width: 300 } }
    function test_textInputsTakeFocusThroughTheScope() {
        const f = createTemporaryObject(focusFieldComp, tc, { y: 10 })
        const a = createTemporaryObject(focusAreaComp, tc, { y: 80 })
        const s = createTemporaryObject(focusSearchComp, tc, { y: 220 })
        f.forceActiveFocus()
        verify(f.editing)
        verify(f.editor.activeFocus)
        f.editor.focus = false               // apps end editing like this
        verify(!f.editing)
        verify(!f.activeFocus)
        f.forceActiveFocus()
        verify(f.editing)
        a.forceActiveFocus()
        verify(a.editing)
        verify(!f.editing)
        s.forceActiveFocus()
        verify(s.active)
        verify(!a.editing)
        keyClick("x")
        compare(s.text, "x")
        s.cancel()
        verify(!s.active)
        verify(!s.activeFocus)
        s.forceActiveFocus()
        verify(s.active)
        keyClick("y")
        compare(s.text, "y")
        f.forceActiveFocus()
        verify(!s.active)
        verify(f.editing)
    }

    Component { id: miniComp; KitButton { text: "Edit"; size: "mini"; style: "gray" } }
    function test_buttonHitAreaAtLeast44() {
        const b = createTemporaryObject(miniComp, tc, { x: 100, y: 100 })
        compare(b.height, 28)
        let n = 0
        b.clicked.connect(() => n++)
        mouseClick(b, b.width / 2, -6)               // 6 pt above the visual
        mouseClick(b, b.width / 2, b.height + 6)     // and below
        compare(n, 2)
        const sizes = { mini: 28, small: 34, medium: 40, large: 50 }
        for (const s in sizes) {
            b.size = s
            compare(b.height, sizes[s])
            const hit = find(b, "buttonHitArea")
            verify(hit.width >= 44 && hit.height >= 44)
        }
        b.compact = true
        b.size = Qt.binding(() => b.compact ? "small" : "large")
        compare(b.height, 34)
    }
    function test_buttonPressScales() {
        const b = createTemporaryObject(btnComp, tc, { x: 50, y: 50 })
        const v = find(b, "buttonVisual")
        mousePress(b)
        tryVerify(() => v.scale < 0.97, 1000)
        mouseRelease(b)
        tryVerify(() => Math.abs(v.scale - 1) < 0.001, 2000)
    }
    function test_buttonBusyIgnoresTaps() {
        const b = createTemporaryObject(btnComp, tc, { x: 50, y: 50, busyText: "Saving" })
        let n = 0
        b.clicked.connect(() => n++)
        b.busy = true
        verify(find(b, "buttonSpinner").visible)
        compare(find(b, "buttonLabel").text, "Saving")
        mouseClick(b)
        compare(n, 0)
        b.busy = false
        compare(find(b, "buttonLabel").text, "Go")
        mouseClick(b)
        compare(n, 1)
    }
    function test_buttonSlideOutCancels() {
        const b = createTemporaryObject(btnComp, tc, { x: 50, y: 300 })
        let n = 0
        b.clicked.connect(() => n++)
        mousePress(b, 10, 10)
        mouseMove(b, 10, -40)                        // inside the 70 pt slack: still armed
        verify(b.pressed)
        mouseMove(b, 10, -120)                       // beyond: cancelled
        verify(!b.pressed)
        mouseRelease(b, 10, -120)
        compare(n, 0)
        mousePress(b, 10, 10)
        mouseMove(b, 10, -120)
        mouseMove(b, 10, 10)                         // back inside re-arms
        verify(b.pressed)
        mouseRelease(b, 10, 10)
        compare(n, 1)
    }

    Component { id: iconComp; KitIcon { name: "chevron-right"; size: 32 } }
    function test_iconRenders() {
        const i = createTemporaryObject(iconComp, tc)
        compare(i.width, 32)
        i.name = "no-such-icon"      // falls back to the info glyph, no warning
        compare(i.height, 32)
    }
}
