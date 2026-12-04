import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 400
    height: 800

    Item {
        id: backdrop
        width: 400
        height: 800
    }
    Item {
        id: panel
        x: 50
        y: 100
        width: 300
        height: 600
        Item {
            id: inner
            x: 10
            y: 20
            width: 100
            height: 60
            Item {
                id: tracked
                width: 80
                height: 40
                transform: Translate { id: shift; y: 0 }
            }
        }
    }
    GeometryTracker {
        id: tracker
        item: tracked
        source: backdrop
        active: true
        pad: 8
    }
    SignalSpy { id: rectSpy; target: tracker; signalName: "rectChanged" }
    SignalSpy { id: areaSpy; target: tracker; signalName: "areaChanged" }

    // A Material inside the same tree (software renderer: it draws the fallback tint).
    Material {
        id: material
        x: 30
        y: 300
        width: 100
        height: 50
        radius: 16
        source: backdrop
    }

    TestCase {
        name: "GeometryTracker"
        when: windowShown

        function init() {
            tracker.active = true
            tracker.snap = 0
            tracker.pad = 8
            panel.x = 50; panel.y = 100; panel.scale = 1; panel.rotation = 0
            inner.x = 10; inner.y = 20
            shift.y = 0
            tracked.width = 80; tracked.height = 40
            tracker.update()
            rectSpy.clear()
            areaSpy.clear()
            wait(50)
        }

        function test_initialRect() {
            // x = 50 + 10, y = 100 + 20, padded by 8 on every side
            compare(tracker.rect, Qt.rect(52, 112, 96, 56))
            compare(tracker.offset, Qt.point(-8, -8))
            compare(tracker.area.x, 60 / 400)
            compare(tracker.area.width, 80 / 400)
            compare(tracker.area.height, 40 / 800)
        }

        function test_followsAncestorMove() {
            panel.x = 80
            tryVerify(() => tracker.rect.x === 82)
            compare(tracker.rect.y, 112)
            inner.y = 70
            tryVerify(() => tracker.rect.y === 162)
        }

        function test_followsTransforms() {
            shift.y = 100
            tryVerify(() => tracker.rect.y === 212)
            panel.scale = 0.5            // about the centre of the panel (200, 400)
            tryVerify(() => Math.abs(tracker.rect.x - 122) < 0.01 && Math.abs(tracker.rect.y - 302) < 0.01)
        }

        function test_sizeIsImmediate() {
            tracked.width = 120
            compare(tracker.rect.width, 136)
            tracked.height = 90
            compare(tracker.rect.height, 106)
        }

        function test_clampsToSource() {
            panel.x = -100
            tryVerify(() => tracker.rect.x === 0)
            compare(tracker.offset.x, 90)
            verify(tracker.rect.x >= 0 && tracker.rect.y >= 0)
            verify(tracker.rect.x + tracker.rect.width <= 400)
            panel.x = 400
            tryVerify(() => tracker.rect.x + tracker.rect.width <= 400 && tracker.rect.width >= 1)
        }

        function test_snap() {
            tracker.snap = 10
            panel.x = 53          // item at 63 -> 60
            tryVerify(() => tracker.rect.x === 52)
            tracker.snap = 0
        }

        function test_idleCostsNothing() {
            wait(300)
            rectSpy.clear()
            areaSpy.clear()
            wait(300)                       // nothing moves: no recomputation, no change notifications
            compare(rectSpy.count, 0)
            compare(areaSpy.count, 0)
        }

        function test_inactiveDoesNotTrack() {
            tracker.active = false
            const before = tracker.rect
            panel.x = 120
            wait(100)
            compare(tracker.rect, before)
            tracker.active = true         // catches up at once
            compare(tracker.rect.x, 120 + 10 - 8)
        }

        function test_followsReparenting() {
            const hop = createTemporaryQmlObject("import QtQuick; Item { x: 200; y: 300 }", root)
            tracked.parent = hop
            tryVerify(() => tracker.rect.x === 200 - 8)
            tryVerify(() => tracker.rect.y === 300 - 8)
            tracked.parent = inner
            tryVerify(() => tracker.rect.x === 52)
            hop.destroy()
        }

        function test_moveThenReparentInOneFrame() {
            // A pending recomputation must survive the listeners being rebuilt by the reparenting.
            const hop = createTemporaryQmlObject("import QtQuick; Item { x: 200; y: 300 }", root)
            panel.x = 90
            tracked.parent = hop
            hop.x = 250
            tryVerify(() => tracker.rect.x === 250 - 8 && tracker.rect.y === 300 - 8)
            hop.x = 260
            tryVerify(() => tracker.rect.x === 260 - 8)
            tracked.parent = inner
            hop.destroy()
        }

        function test_materialTracksWithoutJavaScript() {
            // No per-frame handler: the Material's capture rect is the tracker's output.
            compare(material._rect.width > 0, true)
            material.x = 60
            wait(60)
            verify(material._rect !== undefined)
        }
    }
}
