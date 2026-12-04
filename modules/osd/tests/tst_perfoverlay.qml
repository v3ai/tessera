import QtQuick
import QtTest
import Tessera.Core
import Tessera.Osd

Item {
    id: root
    width: 393
    height: 851

    // What is under the pill: it must still get the taps.
    MouseArea {
        id: below
        anchors.fill: parent
        property int taps: 0
        onClicked: taps++
    }
    PerfOverlay { id: overlay; anchors.fill: parent }

    // Something that renders frames while a test needs them.
    Rectangle {
        id: mover
        width: 20; height: 20; color: "red"; y: 300
        NumberAnimation on x { id: moveAnim; running: false; from: 0; to: 300; duration: 4000; loops: Animation.Infinite }
    }

    TestCase {
        name: "PerfOverlay"
        when: windowShown

        function test_pillSitsBelowTheStatusBar() {
            const pill = findChild(overlay, "perfOverlayPill")
            verify(pill)
            verify(pill.y >= Theme.statusBarHeight)
            verify(pill.width > 0 && pill.width < root.width)
            verify(Math.abs(pill.x + pill.width / 2 - root.width / 2) < 1)
        }

        function test_textFormats() {
            const idle = overlay.format({ idle: true, gpuLoad: -1, gpuMHz: -1 })
            compare(idle, "idle  ·  GPU n/a")
            const busy = overlay.format({ idle: false, fps: 59, medianMs: 16.7, worstMs: 33.4, dropped: 2, gpuLoad: 41, gpuMHz: 650 })
            compare(busy, "59 fps  ·  16.7 / 33.4 ms  ·  drop 2  ·  GPU 41% 650 MHz")
            compare(overlay.format({ idle: false, fps: 59, medianMs: 16.7, worstMs: 33.4, dropped: 2, hitchMs: 12.34, gpuLoad: 41, gpuMHz: 650 }),
                    "59 fps  ·  16.7 / 33.4 ms  ·  drop 2  ·  hitch 12.3 ms/s  ·  GPU 41% 650 MHz")
            compare(overlay.format({ idle: false, fps: 1, medianMs: 0, worstMs: 0, dropped: 0, gpuLoad: -1, gpuMHz: 650 }),
                    "1 fps  ·  - / - ms  ·  drop 0  ·  GPU n/a 650 MHz")
        }

        // The pill takes no touches: a tap on it reaches what is below.
        function test_tapsGoThrough() {
            const pill = findChild(overlay, "perfOverlayPill")
            const p = pill.mapToItem(root, pill.width / 2, pill.height / 2)
            below.taps = 0
            mouseClick(root, p.x, p.y)
            compare(below.taps, 1)
            verify(!overlay.enabled)
        }

        function init() {
            ShellState.reset()
            AppWindowModel.closeAll()
        }
        function cleanup() {
            moveAnim.running = false
            AppWindowModel.closeAll()
            ShellState.reset()
        }

        // An app launch (here a mock window, which is ready at once) leaves one timeline line.
        function test_launchTimeline() {
            moveAnim.running = true
            wait(100)
            ShellState.beginLaunch("notes", Qt.rect(10, 10, 60, 60))
            wait(100)
            AppWindowModel.addMockWindow("notes")
            tryVerify(() => overlay.stats.lastLaunch !== "", 4000)
            const m = /^launch app=notes splash=(\d+) firstBuffer=(\d+) shown=(\d+) settled=(\d+)$/.exec(overlay.stats.lastLaunch)
            verify(m, overlay.stats.lastLaunch)
            verify(+m[1] >= 0 && +m[1] < 1000)
            verify(+m[2] >= +m[1] - 20 && +m[3] >= +m[2])     // first buffer after the tap, shown after it
        }

        // A gesture is one line, named after what the shell reported.
        function test_interactionLine() {
            moveAnim.running = true
            wait(150)
            ShellState.switcherOpen = true
            wait(400)
            moveAnim.running = false
            tryVerify(() => overlay.stats.lastInteraction !== "", 5000)
            verify(overlay.stats.lastInteraction.indexOf("interaction name=") === 0, overlay.stats.lastInteraction)
            verify(overlay.stats.lastInteraction.indexOf("switcher-open") > 0, overlay.stats.lastInteraction)
            verify(overlay.stats.lastInteraction.indexOf("hitch=") > 0)
        }

        // Without sysfs (mock mode, the host) the overlay still shows, with GPU n/a or a real reading.
        function test_showsWithoutGpu() {
            verify(overlay.text.indexOf("GPU") > 0)
            verify(findChild(overlay, "perfOverlayText").visible)
        }
    }
}
