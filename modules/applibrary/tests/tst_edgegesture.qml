import QtQuick
import QtTest
import Tessera.Core
import Tessera.AppLibrary

Item {
    id: top
    width: 393
    height: 851

    AppLibrary { id: library; anchors.fill: parent }
    // The shell's home gesture sits above everything (z 10, bottom strip, late zone), as in the
    // app switcher module; the library must not take the bottom edge from it.
    EdgeSwipeArea {
        id: homeGesture
        objectName: "testHomeGesture"
        name: "home"
        edge: EdgeSwipeArea.BottomEdge
        lateZone: Theme.edge.lateZone
        z: 10
        travel: Theme.screenHeight * 0.45
        property int startedCount: 0
        property real lastVelocity: 0
        onStarted: startedCount++
        onReleased: (v) => lastVelocity = v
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
    function centerIn(item) { return item.mapToItem(top, item.width / 2, item.height / 2) }

    TestCase {
        name: "AppLibraryEdgeGesture"
        when: windowShown

        // Timing: these strokes are timed in wall-clock ms (the late zone needs 30 pt within
        // 60 ms of the press), so they only pass where events are delivered in real time. ctest
        // label "timing" (modules/applibrary/CMakeLists.txt) keeps them out of QEMU runs.
        function init() {
            ShellState.reset()
            library.endSearch()
            library.closeFolder()
            find(library, "cardsFlick").contentY = 0
            wait(50)
        }

        // ------------------------------------------------------------ bottom swipe goes home (#15 item 4)
        function bottomSwipe(x, y0, y1, ms) {
            const steps = 6
            touchEvent(top).press(0, top, x, y0).commit()
            for (let i = 1; i <= steps; ++i) {
                wait(ms / steps)
                touchEvent(top).move(0, top, x, y0 + (y1 - y0) * i / steps).commit()
            }
            touchEvent(top).release(0, top, x, y1).commit()
        }
        function test_bottomSwipeGoesHome() {
            const flick = find(library, "cardsFlick")
            compare(flick.contentY, 0)
            homeGesture.startedCount = 0
            // 1 px above the bottom edge, 150 ms, in the library's card grid
            bottomSwipe(120, top.height - 1, top.height - 260, 150)
            wait(50)
            compare(homeGesture.startedCount, 1, "the home gesture took the stroke")
            verify(homeGesture.lastVelocity > 0)
            verify(Math.abs(flick.contentY) < 1, "the card list did not scroll: " + flick.contentY)
            // also a short, quick one starting just above the strip
            homeGesture.startedCount = 0
            bottomSwipe(200, top.height - 20, top.height - 120, 100)
            wait(50)
            compare(homeGesture.startedCount, 1)
            verify(Math.abs(flick.contentY) < 1, "the card list did not scroll: " + flick.contentY)
        }
        function test_scrollAboveBottomEdgeStillScrolls() {
            const flick = find(library, "cardsFlick")
            homeGesture.startedCount = 0
            bottomSwipe(120, top.height - 120, top.height - 400, 400)
            wait(50)
            compare(homeGesture.startedCount, 0)
            verify(flick.contentY > 20, "scrolled: " + flick.contentY)
            flick.contentY = 0
        }
    }
}
