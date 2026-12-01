// ContinuousRect - rounded rectangle with continuous-curvature corners (foundations spec 6.1):
// the curve starts earlier along each edge and ramps its curvature up instead of jumping from a
// straight line into a circular arc, so it looks softer than a Rectangle of the same radius.
//   ContinuousRect { width: 300; height: 120; radius: KitTheme.radius.groupedCard; color: KitTheme.groupedRowBackground }
//   ContinuousRect { radius: 26; bottomLeftRadius: 0; bottomRightRadius: 0 }      // per corner
// Each corner: a cubic Bezier, a circular arc over the middle of the turn and a mirrored Bezier;
// `smoothing` 0 gives a plain circular corner. When an edge is too short the smoothing shrinks
// until the corner is a plain arc (capsules end in semicircles).
// Use it for containers with radius >= 12; small controls and capsules may keep Rectangle.
import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property real radius: 0
    property real topLeftRadius: -1          // -1 = `radius`
    property real topRightRadius: -1
    property real bottomLeftRadius: -1
    property real bottomRightRadius: -1
    property real smoothing: 0.6
    property color color: "#FFFFFF"
    property real borderWidth: 0
    property color borderColor: "transparent"

    function _r(v) { return v >= 0 ? v : radius }

    // One corner, drawn clockwise from the end of the previous edge. Figma-style smoothing maths:
    // the corner occupies `p` of each edge; the arc spans (1 - smoothing) of the quarter turn.
    function _corner(r, budget) {
        r = Math.max(0, Math.min(r, budget))
        if (r <= 0)
            return null
        let s = smoothing
        let p = (1 + s) * r
        if (p > budget) {
            s = Math.max(0, Math.min(s, budget / r - 1))
            p = Math.min(p, budget)
        }
        const arcMeasure = 90 * (1 - s)
        const arcLen = Math.sin(arcMeasure / 2 * Math.PI / 180) * r * Math.SQRT2
        const alpha = (90 - arcMeasure) / 2 * Math.PI / 180
        const beta = 45 * s * Math.PI / 180
        const p34 = r * Math.tan(beta / 2)
        const c = p34 * Math.cos(alpha)
        const d = c * Math.tan(alpha)
        const b = (p - arcLen - c - d) / 3
        const a = 2 * b
        return { r: r, p: p, a: a, b: b, c: c, d: d, arc: arcLen }
    }
    // Relative path of a corner in a local frame: travelling +x, turning towards +y.
    // (dx, dy) of the local +x axis and (nx, ny) of the local +y axis in item coordinates.
    function _seg(k, ux, uy, vx, vy) {
        if (!k)
            return ""
        function pt(x, y) { return (x * ux + y * vx).toFixed(3) + " " + (x * uy + y * vy).toFixed(3) }
        const cross = ux * vy - uy * vx
        const sweep = cross > 0 ? 1 : 0
        return " c " + pt(k.a, 0) + " " + pt(k.a + k.b, 0) + " " + pt(k.a + k.b + k.c, k.d)
             + " a " + k.r.toFixed(3) + " " + k.r.toFixed(3) + " 0 0 " + sweep + " " + pt(k.arc, k.arc)
             + " c " + pt(k.d, k.c) + " " + pt(k.d, k.b + k.c) + " " + pt(k.d, k.a + k.b + k.c)
    }
    readonly property string _path: {
        if (_flat)
            return ""
        const w = width
        const h = height
        if (w <= 0 || h <= 0)
            return ""
        const budget = Math.min(w, h) / 2
        const tl = _corner(_r(topLeftRadius), budget)
        const tr = _corner(_r(topRightRadius), budget)
        const br = _corner(_r(bottomRightRadius), budget)
        const bl = _corner(_r(bottomLeftRadius), budget)
        const ptl = tl ? tl.p : 0, ptr = tr ? tr.p : 0, pbr = br ? br.p : 0, pbl = bl ? bl.p : 0
        let d = "M " + ptl.toFixed(3) + " 0"
        d += " L " + (w - ptr).toFixed(3) + " 0" + _seg(tr, 1, 0, 0, 1)
        d += " L " + w.toFixed(3) + " " + (h - pbr).toFixed(3) + _seg(br, 0, 1, -1, 0)
        d += " L " + pbl.toFixed(3) + " " + h.toFixed(3) + _seg(bl, -1, 0, 0, -1)
        d += " L 0 " + ptl.toFixed(3) + _seg(tl, 0, -1, 1, 0)
        return d + " Z"
    }

    // Square corners and no border (the middle rows of a GroupedListView card): a plain
    // Rectangle. It is opaque, so the GPU draws it in the opaque pass instead of blending a curve
    // shape, and creating it costs a fraction of a Shape (no path string, no triangulation).
    readonly property bool _flat: borderWidth <= 0 && (topLeftRadius < 0 ? radius : topLeftRadius) <= 0
                                  && (topRightRadius < 0 ? radius : topRightRadius) <= 0
                                  && (bottomLeftRadius < 0 ? radius : bottomLeftRadius) <= 0
                                  && (bottomRightRadius < 0 ? radius : bottomRightRadius) <= 0
    Rectangle {
        anchors.fill: parent
        visible: root._flat
        color: root.color
    }
    Shape {
        anchors.fill: parent
        visible: !root._flat
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: root.color
            strokeColor: root.borderWidth > 0 ? root.borderColor : "transparent"
            strokeWidth: root.borderWidth > 0 ? root.borderWidth : -1
            PathSvg { path: root._path }
        }
    }
}
