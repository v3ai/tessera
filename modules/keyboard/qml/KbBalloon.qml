// KbBalloon - the pop-up outline shared by the key preview and the alternates strip:
// a stem exactly over the pressed key, a neck that widens with concave curves, and a
// rounded head above (docs/specs/keyboard.md 2.6, 2.7). Coordinates are those of the
// parent (the keyboard content); the shape is never clipped by the panel.
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

Item {
    id: root
    property rect keyRect
    property rect headRect
    property real keyRadius: KbStyle.keyRadius
    property real headRadius: KbStyle.previewHeadRadius
    property color fill: KbStyle.keyFill
    // Hide with this instead of `visible`: a Shape that becomes visible again rebuilds its
    // geometry (the outline is triangulated on the GUI thread) and its shadow layer.
    property bool shown: true
    opacity: shown ? 1 : 0
    // Identifies the outline (KeyboardView reuses a balloon whose outline already fits).
    property string outline: ""
    readonly property bool _gl: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown

    // Own geometry = bounding box of the outline (+ room for the shadow), so the GL layer
    // that draws the shadow is not clipped.
    readonly property real _pad: 14
    x: Math.min(keyRect.x, headRect.x) - _pad
    y: headRect.y - _pad
    width: Math.max(keyRect.x + keyRect.width, headRect.x + headRect.width) - Math.min(keyRect.x, headRect.x) + 2 * _pad
    height: keyRect.y + keyRect.height - headRect.y + 2 * _pad

    function _f(v: var): var { return Math.round(v * 100) / 100 }
    readonly property string pathData: {
        var ox = root.x, oy = root.y
        var kL = keyRect.x - ox, kR = keyRect.x + keyRect.width - ox, kT = keyRect.y - oy, kB = keyRect.y + keyRect.height - oy
        var hL = headRect.x - ox, hR = headRect.x + headRect.width - ox, hT = headRect.y - oy, hB = headRect.y + headRect.height - oy
        var r = keyRadius, hr = headRadius
        var mid = (kT + hB) / 2
        var d = "M " + _f(kL + r) + " " + _f(kB)
        d += " Q " + _f(kL) + " " + _f(kB) + " " + _f(kL) + " " + _f(kB - r)
        d += " L " + _f(kL) + " " + _f(kT)
        // Neck, left side: concave S-curve from the key edge out to the head edge.
        d += " C " + _f(kL) + " " + _f(mid) + " " + _f(hL) + " " + _f(mid) + " " + _f(hL) + " " + _f(hB)
        d += " L " + _f(hL) + " " + _f(hT + hr)
        d += " Q " + _f(hL) + " " + _f(hT) + " " + _f(hL + hr) + " " + _f(hT)
        d += " L " + _f(hR - hr) + " " + _f(hT)
        d += " Q " + _f(hR) + " " + _f(hT) + " " + _f(hR) + " " + _f(hT + hr)
        d += " L " + _f(hR) + " " + _f(hB)
        d += " C " + _f(hR) + " " + _f(mid) + " " + _f(kR) + " " + _f(mid) + " " + _f(kR) + " " + _f(kT)
        d += " L " + _f(kR) + " " + _f(kB - r)
        d += " Q " + _f(kR) + " " + _f(kB) + " " + _f(kR - r) + " " + _f(kB)
        d += " Z"
        return d
    }

    Shape {
        id: shape
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: root._gl
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: KbStyle.popupShadow
            shadowVerticalOffset: KbStyle.popupShadowY
            shadowBlur: KbStyle.popupShadowBlur / 32
            autoPaddingEnabled: true
        }
        ShapePath {
            strokeWidth: root._gl ? -1 : 0.5
            strokeColor: root._gl ? "transparent" : KbStyle.popupShadow
            fillColor: root.fill
            PathSvg { path: root.pathData }
        }
    }
}
