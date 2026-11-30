// IndicatorGlyph - own-drawn 14x14 status glyphs, no icon-theme dependency.
// kind: "moon" | "rotationLock" | "alarm" | "location" | "airplane"
import QtQuick
import Tessera.Core

Item {
    id: root
    property string kind: "moon"
    property color color: Theme.label
    implicitWidth: 14
    implicitHeight: 14

    onKindChanged: canvas.requestPaint()
    onColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.scale(width / 14, height / 14)
            ctx.fillStyle = root.color
            ctx.strokeStyle = root.color
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.lineWidth = 1.5
            switch (root.kind) {
            case "moon":
                ctx.beginPath(); ctx.arc(7, 7, 5.6, 0, Math.PI * 2); ctx.fill()
                ctx.globalCompositeOperation = "destination-out"
                ctx.beginPath(); ctx.arc(10, 4.6, 4.6, 0, Math.PI * 2); ctx.fill()
                break
            case "rotationLock":
                ctx.beginPath(); ctx.arc(7, 7, 5.6, -0.2 * Math.PI, 1.55 * Math.PI); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(10.4, 0.6); ctx.lineTo(11.2, 3.6); ctx.lineTo(8.2, 3.4); ctx.fill()
                ctx.fillRect(5, 6.6, 4, 3.4)
                ctx.lineWidth = 1.1
                ctx.beginPath(); ctx.arc(7, 6.6, 1.3, Math.PI, 0); ctx.stroke()
                break
            case "alarm":
                ctx.beginPath(); ctx.arc(7, 7.8, 4.7, 0, Math.PI * 2); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(7, 5.2); ctx.lineTo(7, 7.9); ctx.lineTo(8.8, 8.9); ctx.stroke()
                ctx.lineWidth = 1.6
                ctx.beginPath(); ctx.moveTo(1.6, 3.6); ctx.lineTo(3.4, 1.8); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(12.4, 3.6); ctx.lineTo(10.6, 1.8); ctx.stroke()
                break
            case "location":
                ctx.beginPath()
                ctx.moveTo(12.4, 1.6); ctx.lineTo(8.2, 12.4); ctx.lineTo(6.6, 7.4); ctx.lineTo(1.6, 5.8)
                ctx.closePath(); ctx.fill(); ctx.stroke()
                break
            case "airplane":
                ctx.beginPath()
                ctx.moveTo(7, 0.8); ctx.quadraticCurveTo(8.3, 0.8, 8.3, 2.4); ctx.lineTo(8.3, 5.2)
                ctx.lineTo(13.2, 8.4); ctx.lineTo(13.2, 9.8); ctx.lineTo(8.3, 8.2); ctx.lineTo(8.3, 11.2)
                ctx.lineTo(10.2, 12.6); ctx.lineTo(10.2, 13.4); ctx.lineTo(7, 12.6)
                ctx.lineTo(3.8, 13.4); ctx.lineTo(3.8, 12.6); ctx.lineTo(5.7, 11.2); ctx.lineTo(5.7, 8.2)
                ctx.lineTo(0.8, 9.8); ctx.lineTo(0.8, 8.4); ctx.lineTo(5.7, 5.2); ctx.lineTo(5.7, 2.4)
                ctx.quadraticCurveTo(5.7, 0.8, 7, 0.8)
                ctx.closePath(); ctx.fill()
                break
            }
        }
    }
}
