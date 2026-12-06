// GL check (ctest core.edgefill_gl): EdgeFill below a source whose bottom row is crossed by a
// line of text, a divider and icons must be one flat colour, the source's background (the
// most common colour of that row). Stretching the row (the old fill) drew every glyph as a
// line down the strip. Warns on failure (tessera-shot --strict).
//   tessera-shot --backend xvfb --strict --backdrop none --component modules/core/tests/shots/EdgeFillCheck.qml \
//       --script '[{"wait":1500}]' --out /tmp/edgefill.png
import QtQuick
import Tessera.Core

Item {
    id: root
    width: 393
    height: 400
    property bool checked: false

    // The fill as an image (grabToImage), read back pixel by pixel through a canvas. Both sit
    // under the source: drawn (a canvas paints only while visible), never seen.
    Image {
        id: grabbed
        width: 1
        height: 1
        onStatusChanged: if (status === Image.Ready) probe.requestPaint()
    }
    Canvas {
        id: probe
        width: 393
        height: 1
        onPaint: {
            if (grabbed.status !== Image.Ready)
                return
            const ctx = getContext("2d")
            // The middle row of the fill.
            ctx.drawImage(grabbed, 0, -fill.height / 2, fill.width, fill.height)
            const d = ctx.getImageData(0, 0, width, 1).data
            const tol = 3
            for (let x = 0; x < width; ++x) {
                const r = d[4 * x], g = d[4 * x + 1], b = d[4 * x + 2]
                if (Math.abs(r - 232) > tol || Math.abs(g - 240) > tol || Math.abs(b - 255) > tol) {
                    console.warn("edgefill_gl: not the flat background at x " + x + ": rgb(" + r + ", " + g + ", " + b + ")")
                    root.checked = true
                    return
                }
            }
            root.checked = true
        }
    }

    // A list row cut by the bottom edge: text, a trailing icon and a leading bar cross the last
    // row of pixels (about a quarter of it is not background).
    Rectangle {
        id: source
        width: 393
        height: 100
        color: "#e8f0ff"
        Rectangle { x: 16; y: 70; width: 6; height: 30; color: "#202020" }
        Text {
            x: 36
            y: 84
            text: "Wi-Fi Bluetooth Mobile Data"
            font.pixelSize: 17
            color: "#202020"
        }
        Rectangle { x: 345; y: 80; width: 28; height: 20; radius: 6; color: "#3478f6" }
    }

    EdgeFill {
        id: fill
        y: source.height
        width: source.width
        height: root.height - source.height
        source: source
        onInputsChanged: row.scheduleUpdate()
    }

    Timer {
        interval: 400
        running: true
        onTriggered: fill.grabToImage(function(result) { grabbed.source = result.url })
    }
    Timer {
        interval: 1200
        running: true
        onTriggered: if (!root.checked) console.warn("edgefill_gl: the fill was never checked")
    }
}
