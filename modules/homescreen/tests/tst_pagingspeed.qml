// Home pager speed: how quickly a swipe gets to the next page, and that a second swipe can
// follow the first at once.
//
// Each case records the page the release commits to and, from the release on, the time until
// the pager covered 90 % of the way, came visibly to rest (within half a point of the page) and
// stopped animating. The numbers are logged ("pagingspeed ...") so a change of the pager's
// spring or release rule can be compared before/after; the bounds below are loose enough for a
// loaded CI host. Moves are paced in real time, so the tests skip under QEMU. Three home pages:
// middle + 2 is the App Library.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.HomeScreen

Item {
    id: root
    width: 393
    height: 851

    Rectangle { anchors.fill: parent; color: "#5a4fa0" }
    HomeScreen { id: home; anchors.fill: parent }

    TestCase {
        id: tc
        name: "HomePagingSpeed"
        when: windowShown

        readonly property int stepMs: 8           // a 125 Hz touch panel
        readonly property int middle: 1

        // pager trace from the release on: [ms since release, page position]
        property var trace: []
        property real t0: 0
        property bool recording: false
        Connections {
            target: home
            enabled: tc.recording
            function onPagePositionChanged() { tc.trace.push([Date.now() - tc.t0, home.pagePosition]) }
        }

        function init() {
            ShellState.reset()
            home.layoutModel.load()
            home.addWidget("weather", "large")
            home.addWidget("calendar", "large")
            verify(home.layoutModel.pageCount >= 3, "three home pages, got " + home.layoutModel.pageCount)
            home.goToPage(middle, true)
            settle()
        }
        function cleanup() {
            recording = false
            ShellState.reset()
            home.layoutModel.load()
            settle()
        }
        function settle() {
            wait(40)
            tryVerify(() => !home.pageAnimating && Math.abs(home.pagePosition - Math.round(home.pagePosition)) < 0.002,
                      3000 * Session.timeoutScale, "the pager comes to rest")
        }
        function needsRealTime() {
            if (Session.timeoutScale > 1)
                skip("needs real-time finger velocity (Session.timeoutScale > 1)")
        }

        // A touch stroke from (x0, y) by dx in `ms`; `holdMs` at the end without moving.
        function stroke(x0, y, dx, ms, holdMs) {
            const n = Math.max(2, Math.round(ms / stepMs))
            const seq = touchEvent(root)
            seq.press(0, root, x0, y).commit()
            for (let i = 1; i <= n; ++i) {
                wait(stepMs)
                seq.move(0, root, x0 + dx * i / n, y).commit()
            }
            if (holdMs > 0) wait(holdMs)
            seq.release(0, root, x0 + dx, y).commit()
        }
        function startRecording() {
            trace = []
            t0 = Date.now()
            recording = true
        }
        // Times (ms after the release) for the trace to cover 90 % of the way from `from` to
        // `to`, to stay within half a point of `to`, and for the spring to stop.
        function timings(from, to) {
            const near = 0.5 / root.width
            let t90 = -1, rest = -1
            for (const s of trace) {
                if (t90 < 0 && Math.abs(to - s[1]) <= 0.1 * Math.abs(to - from)) t90 = s[0]
                if (Math.abs(s[1] - to) > near) rest = -1
                else if (rest < 0) rest = s[0]
            }
            return { t90: t90, rest: rest }
        }
        function measure(tag, from, to) {
            tryVerify(() => !home.pageAnimating, 3000, tag + ": the spring stops")
            const stop = Date.now() - t0
            recording = false
            console.log("pagingspeed drag threshold", Qt.styleHints.startDragDistance, "pt")
            const page = Math.round(home.pagePosition)
            const t = timings(from, to)
            console.log("pagingspeed", tag, "page", from, "->", page, "| 90% at", t.t90, "ms, at rest",
                        t.rest, "ms, spring stopped", stop, "ms")
            return { page: page, t90: t.t90, rest: t.rest, stop: stop }
        }

        // A short quick flick (40 pt in 48 ms, ~830 pt/s) goes one page, both ways, and is there
        // in about a third of a second.
        function test_shortFlick() {
            needsRealTime()
            for (const dir of [-1, 1]) {
                home.goToPage(middle, true)
                settle()
                const x0 = dir < 0 ? 300 : 93
                stroke(x0, 420, dir * 40, 48, 0)
                startRecording()
                const before = home.pagePosition
                const r = measure("short flick " + (dir < 0 ? "next" : "prev"), before, middle - dir)
                compare(r.page, middle - dir, "a short quick flick changes the page")
                verify(r.rest > 0 && r.rest < 450, "at rest within 450 ms, took " + r.rest)
                settle()
            }
        }

        // The smallest flick that pages, and the share of the width a slow drag needs.
        function test_thresholds() {
            needsRealTime()
            let flickMin = -1
            for (const d of [12, 16, 20, 30, 40]) {        // pt in d/0.9 ms (~900 pt/s)
                home.goToPage(middle, true)
                settle()
                stroke(300, 420, -d, Math.max(16, d / 0.9), 0)
                settle()
                if (Math.round(home.pagePosition) === middle + 1) { flickMin = d; break }
            }
            console.log("pagingspeed flick commits from", flickMin, "pt (" + Math.round(100 * flickMin / root.width) + "% of the width)")
            verify(flickMin > 0 && flickMin <= 0.15 * root.width, "a quick flick of 15 % of the width pages")

            // slow drags (~150 pt/s, lifted while still moving)
            let slowMin = -1
            for (const f of [0.25, 0.30, 0.35, 0.40, 0.45, 0.50, 0.55]) {
                home.goToPage(middle, true)
                settle()
                const d = f * root.width
                stroke(340, 420, -d, d / 0.15, 0)
                settle()
                if (Math.round(home.pagePosition) === middle + 1) { slowMin = f; break }
            }
            console.log("pagingspeed slow drag (~150 pt/s) commits from", Math.round(slowMin * 100) + "% of the width")
            verify(slowMin >= 0.25 && slowMin <= 0.5, "a slow drag commits between 25 and 50 %, got " + slowMin)
        }

        // A slow drag to 45 % of the width, released at rest, goes back; one to 55 % goes on.
        function test_slowHalfDrag() {
            for (const f of [0.45, 0.55]) {
                home.goToPage(middle, true)
                settle()
                const d = f * root.width
                stroke(360, 420, -d, 800, 160)
                startRecording()
                const before = home.pagePosition
                const want = f > 0.5 ? middle + 1 : middle
                const r = measure("slow drag " + Math.round(f * 100) + "%", before, want)
                compare(r.page, want)
                verify(r.rest > 0 && r.rest < 600, "at rest within 600 ms, took " + r.rest)
                settle()
            }
        }

        // Two quick flicks in a row, the second while the first is still settling: two pages on,
        // and the second stroke moves the pager as soon as it passes the drag threshold.
        function test_doubleSwipe() {
            needsRealTime()
            for (const gap of [40, 120]) {
                home.goToPage(middle, true)
                settle()
                stroke(300, 420, -40, 48, 0)
                wait(gap)
                verify(home.pageAnimating, "the first settle is still running")
                const caughtAt = home.pagePosition
                // second flick: does the pager follow it before the release?
                const seq = touchEvent(root)
                seq.press(0, root, 300, 420).commit()
                let followed = false
                const n = 6
                for (let i = 1; i <= n; ++i) {
                    wait(stepMs)
                    seq.move(0, root, 300 - 40 * i / n, 420).commit()
                }
                wait(1)
                followed = home.pagePosition > caughtAt + 10 / root.width
                seq.release(0, root, 260, 420).commit()
                startRecording()
                const before = home.pagePosition
                const r = measure("double swipe (second " + gap + " ms after the first)", before, middle + 2)
                verify(followed, "the second stroke drags the pager (caught at " + caughtAt + ")")
                compare(r.page, middle + 2, "two flicks, two pages")
                settle()
            }
        }

        // The hand-off from the finger to the spring keeps the page moving: the first frame after
        // the release moves it on in the swipe's direction (no held frame, no step back). Logged:
        // the time from the release to that frame and its step, to compare on the phone.
        function test_releaseHandOffKeepsMoving() {
            needsRealTime()
            for (const dir of [-1, 1]) {
                home.goToPage(middle, true)
                settle()
                const x0 = dir < 0 ? 300 : 93
                const n = 8
                const seq = touchEvent(root)
                seq.press(0, root, x0, 420).commit()
                for (let i = 1; i <= n; ++i) {
                    wait(stepMs)
                    seq.move(0, root, x0 + dir * 60 * i / n, 420).commit()
                }
                wait(stepMs)
                const atRelease = home.pagePosition
                startRecording()
                seq.release(0, root, x0 + dir * 60, 420).commit()
                tryVerify(() => trace.some(t => Math.abs(t[1] - atRelease) > 1e-6), 1000 * Session.timeoutScale,
                          "the spring moves the page after the release")
                const first = trace.find(t => Math.abs(t[1] - atRelease) > 1e-6)
                recording = false
                console.log("pagingspeed release hand-off", dir < 0 ? "next" : "prev", "| first move",
                            first[0], "ms after the release, step", ((first[1] - atRelease) * root.width).toFixed(2), "pt")
                verify(-dir * (first[1] - atRelease) > 0, "the first step after the release goes on, got "
                       + (first[1] - atRelease) * root.width + " pt")
                settle()
                compare(Math.round(home.pagePosition), middle - dir)
            }
        }

        // Reduce motion: the release jumps to the page.
        function test_reduceMotionJumps() {
            ShellState.reduceMotion = true
            stroke(360, 420, -0.6 * root.width, 300, 120)
            compare(home.pagePosition, middle + 1)
            verify(!home.pageAnimating)
            ShellState.reduceMotion = false
        }
    }
}
