import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitProgress"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.darkOverride = -1
        KitSettings.reduceMotionOverride = 0
        KitHaptics.reset()
    }
    function cleanup() {
        KitSettings.reduceMotionOverride = -1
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

    Component { id: spinnerComp; Spinner { } }
    function test_spinnerStepsDiscretely() {
        const s = createTemporaryObject(spinnerComp, tc, { x: 20, y: 20 })
        compare(s.width, 20)
        compare(s.stepInterval, 125)
        // the head moves by exactly one spoke per step: sample it and look at the deltas
        let last = s.head, steps = 0
        const t0 = Date.now()
        s.headChanged.connect(() => {
            compare((last + 1) % 8, s.head)
            last = s.head
            steps++
        })
        wait(1000)
        const per = (Date.now() - t0) / steps
        verify(steps >= 5 && steps <= 9, "steps in 1 s: " + steps)
        verify(per >= 100, "ms per step: " + per)
        // opacity falls from the head backwards
        const headSpoke = find(s, "spinnerSpoke" + s.head)
        const behind = find(s, "spinnerSpoke" + ((s.head + 7) % 8))
        const ahead = find(s, "spinnerSpoke" + ((s.head + 1) % 8))
        compare(headSpoke.opacity, 1)
        verify(behind.opacity > ahead.opacity)
        fuzzyCompare(ahead.opacity, 0.25, 0.001)
        // stopping fades it out
        s.running = false
        tryCompare(s, "visible", false, 1000)
        s.running = true
        tryCompare(s, "opacity", 1, 1000)
        // reduce motion: half speed, still stepping
        KitSettings.reduceMotionOverride = 1
        compare(s.stepInterval, 250)
    }

    Component { id: barComp; ProgressBar { width: 200 } }
    function test_progressBarAnimatesUpJumpsDown() {
        const b = createTemporaryObject(barComp, tc, { x: 20, y: 100 })
        const fill = find(b, "progressFill")
        verify(!fill.visible)
        // Any frame between start and end shows it animates (a fixed wait misses the first frame
        // on a slow host).
        let between = 0
        b.displayedProgressChanged.connect(() => {
            if (b.displayedProgress > 0 && b.displayedProgress < 0.5)
                between++
        })
        b.progress = 0.5
        tryVerify(() => Math.abs(b.displayedProgress - 0.5) < 0.002, 2000 * KitSettings.timeoutScale)
        verify(between > 0, "animating up: no frame between 0 and 0.5")
        fuzzyCompare(fill.width, 100, 1)
        b.progress = 0.2                         // decrease: jumps, never runs backwards
        compare(b.displayedProgress, 0.2)
        fuzzyCompare(fill.width, 40, 0.5)
        b.progress = 0.001                       // a nub at least as wide as the track is tall
        compare(fill.width, b.trackHeight)
        b.label = "Downloading"
        b.valueText = "3 of 12"
        verify(b.implicitHeight > b.trackHeight + 10)
    }

    Component { id: ringComp; ProgressRing { cancellable: true; progress: 0.4 } }
    function test_progressRingStopButtonCancels() {
        const r = createTemporaryObject(ringComp, tc, { x: 100, y: 200 })
        compare(r.width, 28)
        fuzzyCompare(r.displayedProgress, 0.4, 0.001)
        verify(find(r, "ringStop").visible)
        let n = 0
        r.cancelled.connect(() => n++)
        mouseClick(r, r.width / 2, r.height / 2)
        compare(n, 1)
        mouseClick(r, r.width / 2, -6)           // the 44 pt hit area reaches past the ring
        compare(n, 2)
        // indeterminate shows the spinner, a value cross-fades back to the ring
        r.indeterminate = true
        tryCompare(find(r, "ringProgress"), "visible", false, 1000)
        verify(find(r, "ringSpinner").visible)
        r.indeterminate = false
        tryCompare(find(r, "ringProgress"), "opacity", 1, 1000)
        r.cancellable = false
        mouseClick(r, r.width / 2, r.height / 2)
        compare(n, 2)
    }
}
