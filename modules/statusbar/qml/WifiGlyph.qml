// WifiGlyph - three arcs and a dot; `level` of 0..3 arcs lit.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "wifiGlyph"
    property int level: 3
    // 3 arcs normally; 2 when the right ear overflows (spec 3.2)
    property int arcs: 3
    property color color: Theme.label
    implicitWidth: arcs >= 3 ? 15.5 : 11
    implicitHeight: 11

    onLevelChanged: canvas.requestPaint()
    onArcsChanged: canvas.requestPaint()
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
            const span = Math.PI / 4          // 90 deg sector
            const radii = root.arcs >= 3 ? [3.9, 7.1, 10.3] : [3.9, 7.1]
            ctx.lineCap = "round"
            ctx.lineWidth = 2.2
            const lit = Math.round(root.level * radii.length / 3)
            for (let i = 0; i < radii.length; ++i) {
                ctx.globalAlpha = i < lit ? 1.0 : 0.30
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
