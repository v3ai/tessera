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

        // Without sysfs (mock mode, the host) the overlay still shows, with GPU n/a or a real reading.
        function test_showsWithoutGpu() {
            verify(overlay.text.indexOf("GPU") > 0)
            verify(findChild(overlay, "perfOverlayText").visible)
        }
    }
}
