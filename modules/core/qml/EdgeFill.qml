// EdgeFill — one flat colour taken from the bottom row of `source`, drawn over the whole item:
// the most common colour among 32 texels across that row (shaders/edgefill.frag), so the
// background wins over text, icons or dividers that cross it. AppSurfaceView fills the strip
// below a client buffer that ends early with it (keyboard inset). Stretching the row itself
// drew every glyph crossing it as a line down the strip.
//
//   EdgeFill { source: surfaceItem; width: ...; height: ...; onInputsChanged: row.scheduleUpdate() }
//
// The row capture is not live (a live source re-renders `source` on every frame it is dirty):
// call `row.scheduleUpdate()` when the source's content may have changed (a client commit).
// `inputsChanged` fires when what is captured changes (source, its size, the texture size).
// The software renderer has no shaders: there the fill is the row's middle texel.
import QtQuick

Item {
    id: root
    // The item whose bottom row is sampled (captured only while the fill is visible).
    property Item source: null
    readonly property alias row: edgeRow
    readonly property bool shaderFill: GraphicsInfo.api !== GraphicsInfo.Software
                                       && GraphicsInfo.api !== GraphicsInfo.Unknown
    signal inputsChanged()

    ShaderEffectSource {
        id: edgeRow
        objectName: "edgeRow"
        anchors.fill: parent
        visible: !root.shaderFill
        sourceItem: root.visible ? root.source : null
        sourceRect: root.source ? Qt.rect(0, root.source.height - 1, root.source.width, 1) : Qt.rect(0, 0, 0, 0)
        // 32: N in edgefill.frag.
        textureSize: Qt.size(root.shaderFill ? 32 : 1, 1)
        hideSource: false
        live: false
        smooth: false
        onSourceItemChanged: root.inputsChanged()
        onSourceRectChanged: root.inputsChanged()
        onTextureSizeChanged: root.inputsChanged()
    }
    // The colour is picked once per update into a 1x1 layer, drawn stretched.
    ShaderEffect {
        objectName: "edgeColor"
        anchors.fill: parent
        visible: root.shaderFill
        property var source: edgeRow
        fragmentShader: Qt.resolvedUrl("shaders/edgefill.frag.qsb")
        layer.enabled: visible
        layer.textureSize: Qt.size(1, 1)
        layer.smooth: false
    }
}
