// FaceGlyph - original line drawing for face unlock: four rounded corner brackets,
// two short eye strokes, a nose hook and a smile arc (2 pt strokes). Own work.
import QtQuick
import Tessera.Core

Item {
    id: root
    property color color: Theme.onWallpaper
    property real lineWidth: 2
    implicitWidth: 30
    implicitHeight: 30

    onColorChanged: canvas.requestPaint()
    onLineWidthChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const w = width, h = height, lw = root.lineWidth
            const s = Math.min(w, h)
            const k = s / 30          // drawn on a 30 pt grid
            const ox = (w - s) / 2, oy = (h - s) / 2
            ctx.strokeStyle = root.color
            ctx.lineWidth = lw
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            const m = lw / 2 + 0.5, arm = 8 * k, r = 4 * k
            function corner(x0: var, y0: var, dx: var, dy: var): void {
                // bracket: arm along y, rounded corner, arm along x
                ctx.beginPath()
                ctx.moveTo(ox + x0, oy + y0 + dy * arm)
                ctx.lineTo(ox + x0, oy + y0 + dy * r)
                ctx.quadraticCurveTo(ox + x0, oy + y0, ox + x0 + dx * r, oy + y0)
                ctx.lineTo(ox + x0 + dx * arm, oy + y0)
                ctx.stroke()
            }
            corner(m, m, 1, 1)
            corner(s - m, m, -1, 1)
            corner(m, s - m, 1, -1)
            corner(s - m, s - m, -1, -1)
            // eyes
            ctx.beginPath()
            ctx.moveTo(ox + 10.5 * k, oy + 10.5 * k); ctx.lineTo(ox + 10.5 * k, oy + 13 * k)
            ctx.moveTo(ox + 19.5 * k, oy + 10.5 * k); ctx.lineTo(ox + 19.5 * k, oy + 13 * k)
            ctx.stroke()
            // nose hook
            ctx.beginPath()
            ctx.moveTo(ox + 15 * k, oy + 10.5 * k)
            ctx.lineTo(ox + 15 * k, oy + 16.5 * k)
            ctx.quadraticCurveTo(ox + 15 * k, oy + 17.5 * k, ox + 13.8 * k, oy + 17.5 * k)
            ctx.stroke()
            // smile
            ctx.beginPath()
            ctx.moveTo(ox + 10.8 * k, oy + 20.2 * k)
            ctx.quadraticCurveTo(ox + 15 * k, oy + 23.6 * k, ox + 19.2 * k, oy + 20.2 * k)
            ctx.stroke()
        }
    }
}
