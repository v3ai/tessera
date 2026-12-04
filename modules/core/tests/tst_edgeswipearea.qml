import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 393
    height: 851

    EdgeSwipeArea {
        id: bottom
        resample: false   // these tests assert exact positions; resampling has its own tests below
        name: "t-bottom"
        edge: EdgeSwipeArea.BottomEdge
        travel: 300
    }
    EdgeSwipeArea {
        id: topRight
        resample: false   // these tests assert exact positions; resampling has its own tests below
        name: "t-topright"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.5
        travel: 200
    }
    EdgeSwipeArea {
        id: left
        resample: false   // these tests assert exact positions; resampling has its own tests below
        name: "t-left"
        edge: EdgeSwipeArea.LeftEdge
    }

    // A full-height unlock-style area over a horizontally swipeable row (lockscreen spec 2.4).
    Item {
        id: deepHost
        anchors.fill: parent
        Rectangle {
            id: rowItem
            y: 640
            width: parent.width
            height: 100
            color: "transparent"
            DragHandler { id: rowDrag; target: null; yAxis.enabled: false }
        }
        EdgeSwipeArea {
            id: deep
            name: "t-deep"
            edge: EdgeSwipeArea.BottomEdge
            thickness: parent.height
            travel: 300
            enabled: false
        }
    }

    // Stand-in for an app / list under the late band: must keep a rejected press.
    MouseArea {
        id: under
        anchors.fill: parent
        enabled: false   // only the late-start tests turn it on
        property int cancels: 0
        property bool gotRelease: false
        onCanceled: cancels++
        onReleased: gotRelease = true
    }
    EdgeSwipeArea {
        id: late
        resample: false   // these tests assert exact positions; resampling has its own tests below
        name: "t-late"
        edge: EdgeSwipeArea.BottomEdge
        lateZone: 24
        travel: 300
        enabled: false
    }
    SignalSpy { id: lateStartedSpy; target: late; signalName: "started" }

    property var seen: []     // distance after every move of the resampling tests
    Connections {
        target: bottom
        function onMoved() { root.seen.push(bottom.distance) }
    }
    SignalSpy { id: startedSpy; target: bottom; signalName: "started" }
    SignalSpy { id: releasedSpy; target: bottom; signalName: "released" }
    SignalSpy { id: trReleasedSpy; target: topRight; signalName: "released" }

    TestCase {
        name: "EdgeSwipeArea"
        when: windowShown

        function drag(x0, y0, x1, y1, steps) {
            mousePress(root, x0, y0)
            for (var i = 1; i <= steps; ++i) {
                mouseMove(root, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps)
                wait(5)
            }
        }

        function cleanup() {
            deep.enabled = false
            late.enabled = false
            under.enabled = false
            ShellState.activeGesture = ""
        }

        function init() {
            ShellState.reset()
            startedSpy.clear()
            releasedSpy.clear()
            trReleasedSpy.clear()
        }

        function test_lateStartGeometry() {
            compare(late.height, Theme.edge.bottom + 24)
            compare(late.y, root.height - Theme.edge.bottom - 24)
        }
        function test_lateStartFastUpClaimsAndFollows() {
            late.enabled = true
            lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            for (var i = 1; i <= 8; ++i) { mouseMove(root, 100, y0 - i * 8); wait(5) }
            verify(late.active)
            // Counts from touch-down: the whole stroke is followed 1:1.
            fuzzyCompare(late.distance, 64, 1)
            mouseRelease(root, 100, y0 - 64)
            verify(!late.active)
        }
        function test_lateStartSlowUpRejected() {
            late.enabled = true
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            for (var i = 1; i <= 10; ++i) { mouseMove(root, 100, y0 - i * 3, 40) }
            verify(!late.active)
            mouseRelease(root, 100, y0 - 30)
        }
        function test_lateStartSidewaysRejected() {
            late.enabled = true
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            for (var i = 1; i <= 6; ++i) { mouseMove(root, 100 + i * 20, y0 - i * 3); wait(5) }
            verify(!late.active)
            mouseRelease(root, 220, y0 - 18)
        }
        function resetUnder() { under.cancels = 0; under.gotRelease = false; under.enabled = true }
        // Fast sideways swipe in the band: the first report is already 14+ pt sideways. The
        // gesture must not start AND must not steal the touch from the item underneath.
        function test_lateStartFastSidewaysKeepsTouchUnderneath() {
            late.enabled = true
            resetUnder(); lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            mouseMove(root, 114, y0, 5)
            mouseMove(root, 140, y0, 5)
            mouseMove(root, 180, y0, 5)
            mouseRelease(root, 180, y0, Qt.LeftButton, Qt.NoModifier, 5)
            compare(lateStartedSpy.count, 0)
            compare(under.cancels, 0, "the item underneath was cancelled")
            verify(under.gotRelease, "the item underneath got its release")
        }
        // Finger rests 80 ms, then 12+ pt up in one report: too slow for a bezel swipe, and the
        // jump past the threshold must not take the grab before the check rejects it.
        function test_lateStartRestThenUpKeepsTouchUnderneath() {
            late.enabled = true
            resetUnder(); lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            mouseMove(root, 100, y0 - 12, 80)
            mouseMove(root, 100, y0 - 60, 5)
            mouseRelease(root, 100, y0 - 60, Qt.LeftButton, Qt.NoModifier, 5)
            compare(lateStartedSpy.count, 0)
            compare(under.cancels, 0)
            verify(under.gotRelease)
        }
        // A typical scroll flick starting in the band (18 pt in 60 ms = 300 pt/s) stays with the content.
        function test_lateStartScrollFlickStaysWithContent() {
            late.enabled = true
            resetUnder(); lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            for (var i = 1; i <= 6; ++i) mouseMove(root, 100, y0 - i * 3, 10)
            for (i = 1; i <= 6; ++i) mouseMove(root, 100, y0 - 18 - i * 12, 10)
            mouseRelease(root, 100, y0 - 90, Qt.LeftButton, Qt.NoModifier, 10)
            compare(lateStartedSpy.count, 0)
            compare(under.cancels, 0)
            verify(under.gotRelease)
        }
        // A fast bezel swipe (36 pt in 40 ms) starts the gesture and is followed from touch-down.
        function test_lateStartFastBezelSwipeStarts() {
            late.enabled = true
            lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            // 36 pt reached at 30 ms proves the stroke; the claim follows with the next report.
            for (var i = 1; i <= 5; ++i) mouseMove(root, 100, y0 - i * 9, 10)
            verify(late.active)
            for (i = 6; i <= 8; ++i) mouseMove(root, 100, y0 - i * 9, 10)
            fuzzyCompare(late.distance, 72, 1)
            mouseRelease(root, 100, y0 - 72, Qt.LeftButton, Qt.NoModifier, 10)
        }
        // Real touch arrives once per frame (16 ms at 60 Hz, 33 ms on a slow frame): a stroke that
        // reaches 30 pt inside the window is claimed on the NEXT report, which may already be past
        // the window. It must still start; and no stroke may cancel the app's touch without
        // starting the gesture.
        function test_lateStartAtFrameRate_data() {
            return [
                { tag: "625 pt/s, 16 ms reports", step: 10, ms: 16, n: 10, starts: true },
                { tag: "900 pt/s, 16 ms reports", step: 15, ms: 16, n: 8, starts: true },
                { tag: "1000 pt/s, 30 ms reports", step: 30, ms: 30, n: 5, starts: true },
                { tag: "1500 pt/s, 33 ms (slow frame)", step: 50, ms: 33, n: 5, starts: true },
                { tag: "750 pt/s, 8 ms reports", step: 6, ms: 8, n: 20, starts: true },
                { tag: "600 pt/s, 20 ms reports (light graze rule: 12 pt at >= 400 pt/s)", step: 12, ms: 20, n: 8, starts: true },
                { tag: "500 pt/s, 16 ms reports", step: 8, ms: 16, n: 10, starts: true },
                { tag: "300 pt/s, 16 ms reports (scroll flick speed)", step: 5, ms: 16, n: 12, starts: false },
                { tag: "350 pt/s, 12 ms reports", step: 4, ms: 12, n: 16, starts: false }
            ]
        }
        function test_lateStartAtFrameRate(d) {
            late.enabled = true
            resetUnder(); lateStartedSpy.clear()
            var y0 = root.height - 45
            mousePress(root, 100, y0)
            for (var i = 1; i <= d.n; ++i) mouseMove(root, 100, y0 - i * d.step, d.ms)
            mouseRelease(root, 100, y0 - d.n * d.step, Qt.LeftButton, Qt.NoModifier, d.ms)
            verify(lateStartedSpy.count === 1 || under.cancels === 0, "touch taken without a gesture")
            if (d.starts) {
                compare(lateStartedSpy.count, 1)
            } else {
                compare(lateStartedSpy.count, 0)
                compare(under.cancels, 0)
                verify(under.gotRelease)
            }
        }
        function test_lateStartTapIsNotAGesture() {
            late.enabled = true
            lateStartedSpy.clear()
            mousePress(root, 100, root.height - 45)
            mouseRelease(root, 100, root.height - 45)
            compare(lateStartedSpy.count, 0)
        }
        function test_lateStartStripPressKeepsOldBehaviour() {
            late.enabled = true
            var y0 = root.height - 10
            mousePress(root, 100, y0)
            for (var i = 1; i <= 4; ++i) { mouseMove(root, 100, y0 - i * 4); wait(40) }
            verify(late.active, "slow drag from inside the strip still claims at 6 pt")
            mouseRelease(root, 100, y0 - 16)
        }
        function test_lateStartOffByDefault() {
            compare(bottom.height, Theme.edge.bottom)
        }

        function test_geometry() {
            compare(bottom.x, 0)
            compare(bottom.y, root.height - bottom.thickness)
            compare(bottom.width, root.width)
            compare(topRight.x, root.width * 0.5)
            compare(topRight.y, 0)
            compare(topRight.height, Theme.edge.top)
            compare(left.x, 0)
            compare(left.width, Theme.edge.side)
            compare(left.height, root.height)
        }

        function test_swipeUpFromBottom() {
            drag(200, 845, 200, 645, 10)
            verify(bottom.active)
            compare(startedSpy.count, 1)
            compare(ShellState.activeGesture, "t-bottom")
            fuzzyCompare(bottom.distance, 200, 1)
            fuzzyCompare(bottom.progress, 200 / 300, 0.01)
            verify(Math.abs(bottom.lateral) < 1)
            mouseRelease(root, 200, 645)
            compare(releasedSpy.count, 1)
            verify(!bottom.active)
            compare(ShellState.activeGesture, "")
        }

        function test_lateralAlongBottom() {
            drag(100, 845, 260, 835, 12)
            verify(bottom.active)
            fuzzyCompare(bottom.lateral, 160, 1)
            verify(bottom.lateralVelocity > 0)
            mouseRelease(root, 260, 835)
        }

        function test_topRightPullDown() {
            drag(330, 10, 330, 150, 10)
            verify(topRight.active)
            fuzzyCompare(topRight.distance, 140, 1)
            fuzzyCompare(topRight.progress, 0.7, 0.01)
            mouseRelease(root, 330, 150)
            compare(trReleasedSpy.count, 1)
        }

        function test_outsideRangeIgnored() {
            // top-left is outside topRight's range
            drag(60, 10, 60, 150, 10)
            verify(!topRight.active)
            mouseRelease(root, 60, 150)
            compare(trReleasedSpy.count, 0)
        }

        function test_arbitrationBlocksOthers() {
            ShellState.activeGesture = "someone-else"
            drag(200, 845, 200, 645, 10)
            verify(!bottom.active)
            mouseRelease(root, 200, 645)
            compare(releasedSpy.count, 0)
        }

        function test_axisLockDefaults() {
            compare(bottom.axisLock, false)      // thin system strip: sideways quick switch stays possible
            compare(topRight.axisLock, false)
            compare(deep.axisLock, true)         // deeper than the strips: cone check on
        }

        function test_axisLockLeavesHorizontalDragsToRows() {
            deep.enabled = true
            drag(300, 690, 180, 692, 12)
            verify(!deep.active)
            verify(rowDrag.active)
            compare(ShellState.activeGesture, "")
            mouseRelease(root, 180, 692)
            verify(!rowDrag.active)
            // A diagonal drag (outside the 1.2 cone) is not claimed either ...
            drag(200, 700, 260, 640, 10)
            verify(!deep.active)
            mouseRelease(root, 260, 640)
            // ... and the area re-arms for the next press: a vertical drag unlocks.
            drag(200, 700, 202, 500, 10)
            verify(deep.active)
            compare(ShellState.activeGesture, "t-deep")
            verify(!rowDrag.active)
            mouseRelease(root, 202, 500)
            compare(ShellState.activeGesture, "")
            deep.enabled = false
        }

        // homescreen holds activeGesture "homedrag" while an icon is lifted (homescreen CORE-3).
        function test_homeDragClaimBlocksEdges() {
            ShellState.activeGesture = "homedrag"
            drag(200, 845, 200, 645, 10)
            verify(!bottom.active)
            mouseRelease(root, 200, 645)
            drag(330, 10, 330, 150, 10)
            verify(!topRight.active)
            mouseRelease(root, 330, 150)
            compare(releasedSpy.count, 0)
            compare(trReleasedSpy.count, 0)
            ShellState.activeGesture = ""
            drag(200, 845, 200, 645, 10)
            verify(bottom.active)
            mouseRelease(root, 200, 645)
        }

        // Motion spec 2.4: a finger that rests before lifting releases with velocity 0.
        function test_restBeforeLiftHasNoVelocity() {
            drag(200, 845, 200, 700, 6)
            verify(bottom.velocity > 100)
            wait(150)
            mouseRelease(root, 200, 700)
            compare(releasedSpy.count, 1)
            compare(releasedSpy.signalArguments[0][0], 0)
            drag(200, 845, 200, 700, 6)
            mouseRelease(root, 200, 700)
            verify(releasedSpy.signalArguments[1][0] > 100)
        }

        function test_touchSwipe() {
            var t = touchEvent(root)
            t.press(0, root, 200, 845).commit()
            for (var i = 1; i <= 10; ++i) {
                t.move(0, root, 200, 845 - i * 15).commit()
                wait(5)
            }
            verify(bottom.active)
            fuzzyCompare(bottom.distance, 150, 1)
            t.release(0, root, 200, 695).commit()
            compare(releasedSpy.count, 1)
        }

        // Gesture spec 2.4: the release point is the last sample, even when no
        // move reported it, for touch and mouse alike.
        function test_releasePointIsSampled() {
            var t = touchEvent(root)
            t.press(0, root, 200, 845).commit()
            for (var i = 1; i <= 4; ++i) {
                t.move(0, root, 200, 845 - i * 15).commit()
                wait(16)
            }
            // Touch moves are compressed to the next frame; a slow host delivers late.
            tryVerify(function () { return Math.abs(bottom.distance - 60) <= 1 }, 1000 * Session.timeoutScale,
                      "last move delivered: " + bottom.distance)
            t.release(0, root, 200, 765).commit()
            fuzzyCompare(bottom.distance, 80, 1)
            mousePress(root, 200, 845)
            mouseMove(root, 200, 825, 16)
            mouseMove(root, 200, 800, 16)
            mouseRelease(root, 200, 770, Qt.LeftButton, Qt.NoModifier, 16)
            fuzzyCompare(bottom.distance, 75, 1)
            compare(releasedSpy.count, 2)
            verify(releasedSpy.signalArguments[1][0] > 1000, "flick: " + releasedSpy.signalArguments[1][0])
        }

        // ... and a fingertip rolling 2 pt back as it lifts keeps the flick.
        function test_liftOffRollbackKeepsTheFlick() {
            mousePress(root, 200, 845)
            mouseMove(root, 200, 825, 15)
            mouseMove(root, 200, 800, 15)
            mouseMove(root, 200, 775, 15)
            mouseMove(root, 200, 755, 15)
            mouseMove(root, 200, 757, 8)
            mouseRelease(root, 200, 757, Qt.LeftButton, Qt.NoModifier, 8)
            compare(releasedSpy.count, 1)
            verify(releasedSpy.signalArguments[0][0] > 900, "upward flick: " + releasedSpy.signalArguments[0][0])
        }

        // The bottom strip covers the bezel start (30 pt).
        function test_bottomStripHeight() {
            compare(bottom.height, Theme.edge.bottom)
            verify(Theme.edge.bottom >= 30)
            mousePress(root, 200, root.height - 28)
            mouseMove(root, 200, root.height - 48, 16)
            mouseMove(root, 200, root.height - 68, 16)
            verify(bottom.active)
            mouseRelease(root, 200, root.height - 68)
        }

        // ---- resampling: a finger at constant speed, reports at uneven intervals ----

        // Moves a finger up at `speed` pt/s with `gaps` ms between reports (cycled), positions taken
        // from the real elapsed time. Returns the raw distance of the last report.
        function constantSpeedStroke(speed, gaps, n) {
            root.seen = []
            var y0 = 845
            mousePress(root, 200, y0)
            var t0 = Date.now()
            var raw = 0
            for (var i = 0; i < n; ++i) {
                wait(gaps[i % gaps.length])
                raw = speed * (Date.now() - t0) / 1000
                mouseMove(root, 200, y0 - raw)
            }
            return raw
        }

        function test_resampledFollowIsMonotonicAndBoundedBehindTheFinger_data() {
            return [
                { tag: "even 16 ms", gaps: [16] },
                { tag: "uneven 4/28", gaps: [4, 28] },
                { tag: "uneven 8/8/24", gaps: [8, 8, 24] },
                { tag: "burst then stall", gaps: [2, 2, 2, 40] }
            ]
        }
        function test_resampledFollowIsMonotonicAndBoundedBehindTheFinger(data) {
            bottom.resample = true
            var speed = 900
            var raw = constantSpeedStroke(speed, data.gaps, 24)
            var seen = root.seen
            verify(bottom.active)
            verify(seen.length > 8, "moves: " + seen.length)
            for (var i = 1; i < seen.length; ++i)
                verify(seen[i] >= seen[i - 1] - 0.001, "went back at " + i + ": " + seen[i - 1] + " -> " + seen[i])
            // Never ahead of the finger, and at most the offset (plus an uneven gap's worth of
            // extrapolation bound) behind the newest report.
            var maxLag = speed * (Theme.edge.resampleOffsetMs + 40) / 1000
            verify(seen[seen.length - 1] <= raw + 1)
            verify(seen[seen.length - 1] >= raw - maxLag, "last " + seen[seen.length - 1] + " raw " + raw)
            mouseRelease(root, 200, 845 - raw)
            // The finger lifts where it was: the release distance is the last report.
            fuzzyCompare(bottom.distance, raw, 1)
            bottom.resample = false
        }

        // The release velocity is from the raw reports: resampling does not change it.
        function test_resamplingKeepsTheReleaseVelocity() {
            var v = []
            for (var k = 0; k < 2; ++k) {
                bottom.resample = k === 1
                releasedSpy.clear()
                var raw = constantSpeedStroke(1200, [8, 8, 8], 20)
                mouseRelease(root, 200, 845 - raw)
                compare(releasedSpy.count, 1)
                v.push(releasedSpy.signalArguments[0][0])
            }
            bottom.resample = false
            fuzzyCompare(v[1], v[0], v[0] * 0.15)
            verify(v[1] > 900 && v[1] < 1500, "velocity " + v[1])
        }
    }
}
