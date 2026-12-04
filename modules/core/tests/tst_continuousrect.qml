import QtQuick
import QtTest
import Tessera.Core

Item {
    id: root
    width: 200
    height: 200

    Rectangle {
        id: host
        width: 100
        height: 100
        color: "white"
        ContinuousRect {
            id: rect
            anchors.fill: parent
            radius: 24
            color: "blue"
            border.width: 6
            border.color: "red"
        }
    }
    Rectangle {
        id: host2
        x: 100
        width: 100
        height: 100
        color: "white"
        ContinuousRect {
            id: icon
            anchors.fill: parent
            superellipse: true
            color: "black"
        }
    }

    TestCase {
        name: "ContinuousRect"
        when: windowShown

        function px(img, x, y) {
            const s = img.width / 100
            return img.pixel(Math.floor(x * s), Math.floor(y * s))
        }

        function test_borderRingAndFill() {
            const img = grabImage(host)
            const edge = px(img, 50, 2)         // inside the 6 pt border at the top edge
            verify(edge.r > 0.9 && edge.g < 0.1 && edge.b < 0.1, "border: " + edge)
            const mid = px(img, 50, 50)
            verify(mid.b > 0.9 && mid.r < 0.1, "fill: " + mid)
            const corner = px(img, 1, 1)         // outside the rounded corner
            verify(corner.r > 0.9 && corner.g > 0.9 && corner.b > 0.9, "corner: " + corner)
        }

        function test_followsSizeAndColour() {
            host.width = 60
            rect.border.width = 0
            rect.color = "green"
            const img = grabImage(host)
            const s = img.width / 60
            const mid = img.pixel(Math.floor(30 * s), Math.floor(50 * s))
            verify(mid.g > 0.4 && mid.r < 0.1 && mid.b < 0.1, "fill: " + mid)
            host.width = 100
        }

        function test_translucentFillBlends() {
            rect.border.width = 0
            rect.color = Qt.rgba(0, 0, 0, 0.5)
            const mid = px(grabImage(host), 50, 50)
            verify(Math.abs(mid.r - 0.5) < 0.03 && Math.abs(mid.g - 0.5) < 0.03, "blend: " + mid)
            rect.color = "blue"
            rect.border.width = 6
        }

        function test_superellipseMasksCorners() {
            const img = grabImage(host2)
            compare(px(img, 50, 50).r, 0)
            const corner = px(img, 2, 2)
            verify(corner.r > 0.9, "corner: " + corner)
            verify(icon.contains(Qt.point(50, 50)))
            verify(!icon.contains(Qt.point(2, 2)))
        }

        function test_zeroSizeDrawsNothing() {
            host.width = 0
            wait(30)
            host.width = 100
            wait(30)
            const mid = px(grabImage(host), 50, 50)
            verify(mid.b > 0.9, "back again: " + mid)
        }
    }
}
