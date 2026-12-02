// Home pager: both swipe directions take the same, light effort.
//
// Every stroke is run in both directions with the same distance and speed, from several start
// points across the width (including the right-hand 30 pt), with touch and with the mouse, on
// the middle of three home pages. Moves are paced in real time (a finger-speed flick), so the
// tests that need a real release velocity skip under QEMU (Session.timeoutScale > 1).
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
        name: "HomePaging"
        when: windowShown

        readonly property int stepMs: 8           // a 125 Hz touch panel
        readonly property int middle: 1

        function init() {
            ShellState.reset()
            home.layoutModel.load()
            // two 4x4 widgets push the icons onto a second and third page
            home.addWidget("weather", "large")
            home.addWidget("calendar", "large")
            verify(home.layoutModel.pageCount >= 3, "three home pages, got " + home.layoutModel.pageCount)
            home.goToPage(middle, true)
            settle()
        }
        function cleanup() {
            ShellState.editMode = false
            ShellState.searchOpen = false
            ShellState.searchProgress = 0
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

        // One stroke from (x0, y0) by (dx, dy) in `ms`, lifted while still moving. Returns the
        // pager position just before the release.
        function stroke(x0, y0, dx, dy, ms, touch) {
            const n = Math.max(2, Math.round(ms / stepMs))
            const seq = touch ? touchEvent(root) : null
            if (touch) seq.press(0, root, x0, y0).commit()
            else mousePress(root, x0, y0)
            for (let i = 1; i <= n; ++i) {
                wait(stepMs)
                const x = x0 + dx * i / n, y = y0 + dy * i / n
                if (touch) seq.move(0, root, x, y).commit()
                else mouseMove(root, x, y)
            }
            const before = home.pagePosition
            if (touch) seq.release(0, root, x0 + dx, y0 + dy).commit()
            else mouseRelease(root, x0 + dx, y0 + dy)
            return before
        }
        // Page reached by a stroke that starts at rest on `from`.
        function pageAfter(from, x0, y0, dx, dy, ms, touch) {
            home.goToPage(from, true)
            settle()
            stroke(x0, y0, dx, dy, ms, touch)
            const searched = ShellState.searchOpen
            settle()
            if (searched) {
                ShellState.searchOpen = false
                wait(50)
            }
            return searched ? "search" : Math.round(home.pagePosition)
        }

        // ------------------------------------------------------------ light flicks
        // Mirrored flicks of equal length and speed: "next" moves the finger right to left,
        // "prev" left to right. Every one of them changes the page, from anywhere across the width.
        function test_lightFlicksPageBothWays() {
            needsRealTime()
            const xs = [20, 60, 120, 196, 273, 333, 365, 380]   // 365/380: the right-hand 30 pt
            const strokes = [[30, 48], [40, 64], [60, 80], [90, 120]]   // [pt, ms]: 625..750 pt/s
            const failed = []
            for (const touch of [true, false]) {
                for (const s of strokes) {
                    const tag = (touch ? "touch" : "mouse") + " " + s[0] + " pt / " + s[1] + " ms"
                    let row = tag + ":"
                    for (const x of xs) {
                        let next = "-", prev = "-"
                        if (x - s[0] >= 2) {
                            const p = pageAfter(middle, x, 420, -s[0], 0, s[1], touch)
                            next = p === middle + 1 ? "ok" : "MISS"
                            if (p !== middle + 1) failed.push("next " + tag + " x " + x + " -> " + p)
                        }
                        if (x + s[0] <= root.width - 2) {
                            const p = pageAfter(middle, x, 420, s[0], 0, s[1], touch)
                            prev = p === middle - 1 ? "ok" : "MISS"
                            if (p !== middle - 1) failed.push("prev " + tag + " x " + x + " -> " + p)
                        }
                        row += "  x" + x + " " + next + "/" + prev
                    }
                    console.log("paging", row)
                }
            }
            compare(failed.length, 0, "flicks that did not page: " + failed.join("; "))
        }

        // A thumb draws an arc, so a page swipe starts diagonally, up or down. Any stroke that is
        // not clearly a pull-down pages, in both directions; a steep pull-down still opens search.
        function test_curvedStrokesPageBothWays() {
            needsRealTime()
            const failed = []
            for (const touch of [true, false]) {
                for (const r of [-1.6, -1.2, -0.8, -0.4, 0.4, 0.8]) {   // dy per |dx|; < 0 is upwards
                    const next = pageAfter(middle, 300, 450, -70, 70 * r, 96, touch)
                    const prev = pageAfter(middle, 93, 450, 70, 70 * r, 96, touch)
                    console.log("paging", touch ? "touch" : "mouse", "dy/|dx|", r, "next", next, "prev", prev)
                    if (next !== middle + 1) failed.push((touch ? "touch" : "mouse") + " next " + r + " -> " + next)
                    if (prev !== middle - 1) failed.push((touch ? "touch" : "mouse") + " prev " + r + " -> " + prev)
                }
                // clearly downwards: search, not paging, either way
                compare(pageAfter(middle, 300, 300, -50, 90, 96, touch), "search")
                compare(pageAfter(middle, 93, 300, 50, 90, 96, touch), "search")
            }
            compare(failed.length, 0, "curved strokes that did not page: " + failed.join("; "))
        }

        // ------------------------------------------------------------ drags
        // While the finger is down the pages follow it 1:1 in both directions; lifted after
        // resting, the pager goes to the nearest page, the same distance either way.
        function test_dragFollowsFingerAndSettlesSymmetrically() {
            for (const touch of [true, false]) {
                for (const dir of [-1, 1]) {
                    for (const d of [120, 260]) {       // under / over half a page
                        home.goToPage(middle, true)
                        settle()
                        const x0 = dir < 0 ? 330 : 63
                        const seq = touch ? touchEvent(root) : null
                        if (touch) seq.press(0, root, x0, 420).commit()
                        else mousePress(root, x0, 420)
                        const n = 10
                        for (let i = 1; i <= n; ++i) {
                            const x = x0 + dir * d * i / n
                            if (touch) seq.move(0, root, x, 420).commit()
                            else mouseMove(root, x, 420)
                            wait(stepMs)
                            // 1:1 once past the drag threshold: the page moved exactly as far as
                            // the finger, measured from where it pressed (touch moves arrive with
                            // the next frame)
                            const want = middle - dir * d * i / n / root.width
                            if (i >= 3)
                                tryVerify(() => Math.abs(home.pagePosition - want) < 0.002, 500 * Session.timeoutScale,
                                          "1:1 at " + dir * d * i / n + " pt: " + home.pagePosition + " vs " + want)
                        }
                        wait(160)                       // rested: no flick
                        if (touch) seq.release(0, root, x0 + dir * d, 420).commit()
                        else mouseRelease(root, x0 + dir * d, 420)
                        settle()
                        const want = d > root.width / 2 ? middle - dir : middle
                        compare(Math.round(home.pagePosition), want,
                                (touch ? "touch" : "mouse") + " drag " + dir * d + " pt")
                    }
                }
            }
        }

        // A flick's release velocity carries into the settle spring, in either direction.
        function test_releaseVelocityCarriesIntoSpring() {
            needsRealTime()
            for (const dir of [-1, 1]) {
                home.goToPage(middle, true)
                settle()
                const x0 = dir < 0 ? 280 : 113
                stroke(x0, 420, dir * 60, 0, 80, true)
                const v = home.pageVelocity              // pages/s, + = towards the next page
                verify(-dir * v > 0.3, "the spring starts with the finger's velocity, got " + v)
                verify(Math.abs(v) < 12, "without overshoot, got " + v)
                settle()
                compare(home.pagePosition, middle - dir)
            }
        }

        // ------------------------------------------------------------ the ends
        // Out of the App Library (swipe right) as lightly as into it. The finger lands on the
        // library's icons and lists, which accept the press: the pager used to sample no velocity
        // before its threshold there, and a list that had begun to drag kept believing it was
        // dragging and ate the next swipe (about half of these strokes stayed in the library).
        function test_lightFlicksLeaveTheLibrary() {
            needsRealTime()
            const lib = home.layoutModel.pageCount, last = lib - 1
            const cards = findChild(home, "cardsFlick")
            const failed = []
            let n = 0
            for (const touch of [true, false])
                for (const s of [[30, 48], [60, 80]])
                    for (const x of [60, 120, 196, 273])
                        // dy per dx: level and a thumb's arc (the steep one with touch only: the mouse
                        // reaches both thresholds on the same move, and that tie scrolls the cards)
                        for (const r of touch ? [0, -0.4, 0.4, -0.8] : [0, -0.4, 0.4]) {
                            ++n
                            const p = pageAfter(lib, x, 420, s[0], r * s[0], s[1], touch)
                            if (p !== last) failed.push((touch ? "touch " : "mouse ") + s[0] + " pt x " + x + " dy " + r + " -> " + p)
                            verify(!cards.dragging, "the cards do not keep a drag the pager took")
                        }
            compare(failed.length, 0, failed.length + " of " + n + " flicks stayed in the library: " + failed.join("; "))
        }
        // On the App Library a vertical stroke scrolls the cards and leaves the pager alone.
        function test_libraryScrollsVerticallyWithoutPaging() {
            const lib = home.layoutModel.pageCount
            home.goToPage(lib, true)
            settle()
            const cards = findChild(home, "cardsFlick")
            verify(cards.contentHeight > cards.height, "enough cards to scroll")
            const y0 = cards.contentY
            const stage = findChild(home, "homeStage")
            mousePress(root, 120, 700)
            let paged = false
            for (let i = 1; i <= 12; ++i) {
                mouseMove(root, 120 + i * 0.5, 700 - i * 25)
                wait(10)
                if (stage.dragMode !== "" || Math.abs(home.pagePosition - lib) > 0.001) paged = true
            }
            verify(cards.contentY > y0 + 100, "the cards scrolled, contentY " + cards.contentY)
            mouseRelease(root, 126, 400)
            verify(!paged, "the pager stayed out of a vertical stroke")
            settle()
            compare(Math.round(home.pagePosition), lib)
            tryVerify(() => !cards.moving, 3000)
        }
        function test_endsKeepTodayLibraryAndRubberBand() {
            needsRealTime()
            const last = home.layoutModel.pageCount - 1
            compare(pageAfter(0, 120, 420, 40, 0, 64, true), -1)              // Today on the left
            compare(pageAfter(last, 273, 420, -40, 0, 64, true), last + 1)    // App Library on the right
            verify(ShellState.appLibraryOpen)
            compare(pageAfter(last + 1, 120, 420, 40, 0, 64, true), last)     // and back
            verify(!ShellState.appLibraryOpen)
            // editing: no Today / App Library; a flick past either end rubber-bands back
            ShellState.editMode = true
            wait(50)
            for (const end of [[0, 1], [last, -1]]) {
                home.goToPage(end[0], true)
                settle()
                const x0 = end[1] > 0 ? 40 : 353
                mousePress(root, x0, 30)                  // the band above the grid, off the items
                for (let i = 1; i <= 10; ++i) { mouseMove(root, x0 + end[1] * 20 * i, 30); wait(stepMs) }
                const over = (end[0] - home.pagePosition) * end[1]
                verify(over > 0.05 && over < 0.5, "rubber-banded past the end: " + over)
                mouseRelease(root, x0 + end[1] * 200, 30)
                settle()
                compare(home.pagePosition, end[0])
            }
        }
    }
}
