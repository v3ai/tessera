// WifiGlyph - three arcs and a dot; `level` of 0..3 arcs lit.
//
// Everything is drawn inside the item: the outer arc with its stroke ends `inkMargin` below
// the top edge and inside the sides, the dot sits on the bottom edge. (The arcs used to be
// 0.9 pt taller than the item, so the canvas cut the top of the outer arc flat.)
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "wifiGlyph"
    property int level: 3
    // 3 arcs normally; 2 when the right ear overflows (spec 3.2)
    property int arcs: 3
    property color color: Theme.label

    readonly property real lineWidth: 2
    readonly property real dotRadius: 1.5
    readonly property var radii: arcs >= 3 ? [3.6, 6.4, 9.2] : [3.6, 6.4]
    readonly property real outerRadius: radii[radii.length - 1]
    readonly property real inkMargin: 0.25
    // Half of the 90 degree sector the arcs span.
    readonly property real span: Math.PI / 4
    // Centre of the arcs and of the dot.
    readonly property real centreX: width / 2
    readonly property real centreY: height - dotRadius
    // What is painted, in item coordinates (tests: it must lie inside the item).
    readonly property rect inkRect: {
        const half = outerRadius * Math.sin(span) + lineWidth / 2
        const top = centreY - outerRadius - lineWidth / 2
        return Qt.rect(centreX - half, top, 2 * half, height - top)
    }
    implicitWidth: Math.ceil(2 * (outerRadius * Math.sin(span) + lineWidth / 2 + inkMargin))
    implicitHeight: Math.ceil(outerRadius + lineWidth / 2 + dotRadius + inkMargin)

    onLevelChanged: canvas.requestPaint()
    onArcsChanged: canvas.requestPaint()
    onColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const cx = root.centreX, cy = root.centreY
            const radii = root.radii
            ctx.lineCap = "round"
            ctx.lineWidth = root.lineWidth
            const lit = Math.round(root.level * radii.length / 3)
            for (let i = 0; i < radii.length; ++i) {
                ctx.globalAlpha = i < lit ? 1.0 : 0.30
                ctx.strokeStyle = root.color
                ctx.beginPath()
                ctx.arc(cx, cy, radii[i], -Math.PI / 2 - root.span, -Math.PI / 2 + root.span)
                ctx.stroke()
            }
            ctx.globalAlpha = 1.0
            ctx.fillStyle = root.color
            ctx.beginPath()
            ctx.arc(cx, cy, root.dotRadius, 0, Math.PI * 2)
            ctx.fill()
        }
    }
}
