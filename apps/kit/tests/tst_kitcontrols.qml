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

    function test_motionPresetsMatchSpringBehaviour() {
        verify(KitMotion.snappy.response < KitMotion.smooth.response)
        compare(KitMotion.smooth.dampingFraction, 1.0)
        compare(KitMotion.map(5, 0, 10, 0, 100), 50)
        compare(KitMotion.clamp(5, 0, 1), 1)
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
        compare(KitHaptics.lastEvent, "selection")
        // drag the knob to the left: ends up off
        mousePress(t, 40, 15)
        mouseMove(t, 25, 15)
        mouseMove(t, 8, 15)
        mouseMove(t, 2, 15)
        mouseRelease(t, 2, 15)
        compare(t.checked, false)
        compare(toggled, 2)
        t.enabled = false
        mouseClick(t)
        compare(t.checked, false)
    }

    // ------------------------------------------------------------------ segmented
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

    // ------------------------------------------------------------------ stepper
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

    Component { id: iconComp; KitIcon { name: "chevron-right"; size: 32 } }
    function test_iconRenders() {
        const i = createTemporaryObject(iconComp, tc)
        compare(i.width, 32)
        i.name = "no-such-icon"      // falls back to the info glyph, no warning
        compare(i.height, 32)
    }
}
