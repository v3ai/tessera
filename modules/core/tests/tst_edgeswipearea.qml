import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 393
    height: 851

    EdgeSwipeArea {
        id: bottom
        name: "t-bottom"
        edge: EdgeSwipeArea.BottomEdge
        travel: 300
    }
    EdgeSwipeArea {
        id: topRight
        name: "t-topright"
        edge: EdgeSwipeArea.TopEdge
        rangeStart: 0.5
        travel: 200
    }
    EdgeSwipeArea {
        id: left
        name: "t-left"
        edge: EdgeSwipeArea.LeftEdge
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

        function init() {
            ShellState.reset()
            startedSpy.clear()
            releasedSpy.clear()
            trReleasedSpy.clear()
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
    }
}
