// WifiGlyph - three arcs and a dot; `level` of 0..3 arcs lit.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "wifiGlyph"
    property int level: 3
    property color color: Theme.label
    implicitWidth: 17
    implicitHeight: 12

    onLevelChanged: canvas.requestPaint()
    onColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const cx = width / 2, cy = height - 0.5
            const span = Math.PI * 0.30
            const radii = [4.6, 8.4, 12.2]
            ctx.lineCap = "round"
            ctx.lineWidth = 2.1
            for (let i = 0; i < 3; ++i) {
                ctx.globalAlpha = i < root.level ? 1.0 : 0.32
                ctx.strokeStyle = root.color
                ctx.beginPath()
                ctx.arc(cx, cy, radii[i], -Math.PI / 2 - span, -Math.PI / 2 + span)
                ctx.stroke()
            }
            ctx.globalAlpha = 1.0
            ctx.fillStyle = root.color
            ctx.beginPath()
            ctx.arc(cx, cy - 0.4, 1.5, 0, Math.PI * 2)
            ctx.fill()
        }
    }
}
