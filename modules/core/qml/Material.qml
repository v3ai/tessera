// Material — blurred, tinted, translucent backdrop ("frosted glass").
//
//   Material { kind: "regular"; radius: Theme.radius.tile; anchors.fill: parent }
//
// It captures the part of `source` (default Backdrops.underlay) that lies behind
// it, blurs + saturates it with MultiEffect and lays the kind's tint on top.
// Kinds: ultraThin, thin, regular, thick, chrome, overlay, dock (see Theme.materials).
//
// Rules:
//  * Use ONE Material per panel; draw tiles/rows on top with Theme.fill colours.
//  * Items that live inside the underlay (dock, folders, widgets) must use
//    `source: Backdrops.wallpaper` (capturing your own ancestor is recursive).
//  * Software renderer (tests) has no shader effects: we draw `fallback`, an
//    opaque-ish tint, so layouts stay readable.
//  * Accessibility > Reduce Transparency draws the kind's opaque `solid` colour (no blur, nothing
//    shows through); Increase Contrast raises the tint alpha and adds a hairline border.
//  * Children pick their label/fill colours from `vibrant` (dark or light set by `darkStyle`).
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property string kind: "regular"
    property Item source: Backdrops.underlay
    property real radius: 0
    // Continuous corners (foundations 6.1) for radii of 12 pt and more; false = circular arcs.
    property bool continuous: radius >= 12
    property bool live: true
    // Overrides (leave undefined to use the kind's values)
    property var tint: undefined
    property real blur: spec.blur
    property real saturation: spec.saturation
    // Extra opacity multiplier for the whole material (e.g. fade in with a gesture)
    property real strength: 1.0

    readonly property var spec: Theme.materials[kind] !== undefined ? Theme.materials[kind] : Theme.materials.regular
    // Appearance of the material (the "overlay" veil is always dark) and the vibrant colour set for
    // content drawn on it (Theme.vibrant*).
    readonly property bool darkStyle: spec.darkStyle === true
    readonly property var vibrant: Theme.vibrantFor(darkStyle)
    readonly property bool reduceTransparency: LiveSettings.reduceTransparency
    // The colour laid over the blurred backdrop on the GL path (with the Increase Contrast boost).
    readonly property color tintColor: tint !== undefined ? tint : spec.tint
    // What the tint layer draws now: opaque solid with Reduce Transparency, tint with effects,
    // the translucent fallback on the software renderer.
    readonly property color fillColor: reduceTransparency ? spec.solid : (effectsAvailable ? tintColor : (tint !== undefined ? tint : spec.fallback))
    // Accessibility > Reduce Transparency turns the blur off: the opaque solid colour is used.
    readonly property bool effectsAvailable: !LiveSettings.reduceTransparency
                                             && GraphicsInfo.api !== GraphicsInfo.Software
                                             && GraphicsInfo.api !== GraphicsInfo.Unknown
                                             && source !== null
    readonly property real _pad: 24
    property rect _rect: Qt.rect(0, 0, width, height)

    opacity: strength

    // Capture rect in source coordinates: our bounds padded by _pad (so the blur
    // has real pixels to pull in), clamped to the source so edges never fade to
    // transparent. _off is where that rect starts relative to us.
    property point _off: Qt.point(-_pad, -_pad)

    function updateRect() {
        if (!source || !effectsAvailable)
            return
        var p = root.mapToItem(source, 0, 0)
        var x0 = Math.max(0, p.x - _pad), y0 = Math.max(0, p.y - _pad)
        var x1 = Math.min(source.width, p.x + width + _pad), y1 = Math.min(source.height, p.y + height + _pad)
        var r = Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0))
        if (r.x !== _rect.x || r.y !== _rect.y || r.width !== _rect.width || r.height !== _rect.height)
            _rect = r
        var o = Qt.point(x0 - p.x, y0 - p.y)
        if (o.x !== _off.x || o.y !== _off.y)
            _off = o
    }

    ShaderEffectSource {
        id: capture
        visible: false
        sourceItem: root.effectsAvailable && root.visible ? root.source : null
        sourceRect: root._rect
        live: root.live
        hideSource: false
        width: root._rect.width
        height: root._rect.height
        // Blurred anyway: capture at 1 px per logical point to save fill-rate.
        textureSize: Qt.size(Math.max(1, Math.ceil(width)), Math.max(1, Math.ceil(height)))
        smooth: true
    }

    Item {
        id: mask
        visible: false
        layer.enabled: root.effectsAvailable
        width: capture.width
        height: capture.height
        Rectangle {
            visible: !root.continuous
            x: -root._off.x
            y: -root._off.y
            width: root.width
            height: root.height
            radius: root.radius
            color: "black"
        }
        ContinuousRect {
            visible: root.continuous
            x: -root._off.x
            y: -root._off.y
            width: root.width
            height: root.height
            radius: root.radius
            color: "black"
        }
    }

    MultiEffect {
        x: root._off.x
        y: root._off.y
        width: capture.width
        height: capture.height
        visible: root.effectsAvailable
        source: capture
        autoPaddingEnabled: false
        blurEnabled: true
        blur: root.blur
        blurMax: Theme.blurMax
        saturation: root.saturation
        maskEnabled: true
        maskSource: mask
    }

    // The tint layer: a plain Rectangle for small radii, continuous corners from 12 pt (6.1).
    Rectangle {
        id: tintLayer
        objectName: !root.continuous ? "materialTint" : ""
        visible: !root.continuous
        anchors.fill: parent
        radius: root.radius
        color: root.fillColor
        // Increase Contrast: one hairline inner border.
        border.width: Theme.increaseContrast ? Theme.hairline : 0
        border.color: Theme.materialBorder(root.darkStyle)
    }
    ContinuousRect {
        objectName: root.continuous ? "materialTint" : ""
        visible: root.continuous
        anchors.fill: parent
        radius: root.radius
        color: root.fillColor
        border.width: Theme.increaseContrast ? Theme.hairline : 0
        border.color: Theme.materialBorder(root.darkStyle)
    }

    Connections {
        target: root.Window.window
        enabled: root.effectsAvailable && root.visible
        function onAfterAnimating() { root.updateRect() }
    }
    onWidthChanged: updateRect()
    onHeightChanged: updateRect()
    onSourceChanged: updateRect()
    Component.onCompleted: updateRect()
}
