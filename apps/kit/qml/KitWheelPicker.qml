// KitWheelPicker - one or more drum columns of rows; the row in the centre band is the value.
//
//   KitWheelPicker {
//       columns: [{ model: ["Small", "Medium", "Large"] },                          // a list
//                 { count: 24, labelAt: (i) => String(i), wrap: true, unit: "hours",
//                   alignment: "right", index: 8 },                                   // generated
//                 { count: 60, labelAt: (i) => String(i).padStart(2, "0"), wrap: true }]
//       isEnabled: (column, index) => true                  // optional: disabled rows are skipped
//       onSettled: (column, index) => save(currentIndexes)
//   }
//   picker.setIndex(column, index, animated)
//
// Columns: `model` (array of labels) or `count` + `labelAt(i)`, `wrap` (endless; a virtual index
// space, the model is never repeated), `width` (else widest label + 24 pt, leftover shared),
// `unit` (fixed label after the value), `alignment` "left" | "right" | "center", `index`.
// Each column is a drum: rows rotate away from the band (squashed and faded), the band shows its
// row slightly larger. Touch-down catches a moving drum, the drag follows the finger 1:1, release
// projects the velocity and settles on a row with a spring (never between rows). Ends of
// non-wrapping columns rubber-band. `moved(column, index)` fires live as rows cross the band
// (with a selection tick), `settled(column, index)` once when the drum stops after the person
// moved it. setIndex() is silent. A column's `index` is applied when it is created and again when
// the columns array is rebuilt (so a binding on the value keeps the drums in sync).
import QtQuick

Item {
    id: root
    property var columns: []
    property real rowHeight: 32
    property var isEnabled: null            // function(column, index) -> bool
    property color bandColor: KitTheme.controlFill
    property font font: Qt.font({ family: KitTheme.fontFamily, pixelSize: Math.round(21 * KitTheme.textScale),
                                  features: { "tnum": 1 } })
    readonly property var currentIndexes: _indexes
    readonly property real drumRadius: height / 2.1
    signal moved(int column, int index)
    signal settled(int column, int index)

    implicitWidth: 320
    implicitHeight: 216
    clip: true
    Accessible.role: Accessible.Grouping

    property var _indexes: []
    function setIndex(column, index, animated) {
        const c = columnItem(column)
        if (c)
            c.setIndex(index, animated === undefined ? true : animated)
    }
    function columnItem(i) { return colRepeater.itemAt(i) }
    function _report(column, index) {
        const a = _indexes.slice()
        while (a.length < columns.length)
            a.push(0)
        a.length = columns.length
        a[column] = index
        _indexes = a
    }

    // ---- column widths: widest label + 24 pt (+ unit), leftover shared equally
    FontMetrics { id: fm; font: root.font }
    FontMetrics { id: unitFm; font: KitTheme.body }
    function _count(d) { return d.model !== undefined ? d.model.length : (d.count || 0) }
    function _label(d, i) {
        const n = _count(d)
        if (n <= 0)
            return ""
        const k = ((i % n) + n) % n
        return d.model !== undefined ? String(d.model[k]) : String(d.labelAt ? d.labelAt(k) : k)
    }
    function _unitWidth(d) { return d.unit ? unitFm.advanceWidth(d.unit) + 6 : 0 }
    readonly property var _widths: {
        const out = []
        let used = 0, flexible = 0
        for (const d of columns) {
            let w
            if (d.width !== undefined) {
                w = d.width
            } else {
                const n = _count(d)
                const step = Math.max(1, Math.floor(n / 200))
                let widest = 0
                for (let i = 0; i < n; i += step)
                    widest = Math.max(widest, fm.advanceWidth(_label(d, i)))
                w = widest + 24 + _unitWidth(d)
                flexible++
            }
            out.push(w)
            used += w
        }
        const spare = Math.max(0, width - used)
        for (let i = 0; i < out.length; ++i)
            if (columns[i].width === undefined)
                out[i] += flexible > 0 ? spare / flexible : 0
        return out
    }
    readonly property real _totalWidth: {
        let s = 0
        for (const w of _widths)
            s += w
        return s
    }

    Rectangle {
        id: band
        objectName: "wheelBand"
        x: 8
        width: parent.width - 16
        height: root.rowHeight
        y: (parent.height - height) / 2
        radius: KitTheme.radius.medium - 2
        color: root.bandColor
    }

    Row {
        x: Math.max(0, (root.width - root._totalWidth) / 2)
        height: parent.height
        Repeater {
            id: colRepeater
            model: root.columns.length
            delegate: WheelColumn { }
        }
    }

    component WheelColumn: Item {
        id: col
        required property int index
        readonly property var def: root.columns[index] || ({})
        readonly property int count: root._count(def)
        readonly property bool wrap: !!def.wrap
        readonly property real pitch: root.rowHeight
        readonly property real maxOffset: Math.max(0, (count - 1) * pitch)
        readonly property string alignment: def.alignment || "center"
        readonly property real unitWidth: root._unitWidth(def)
        // The drum position along its surface (row i is centred at i * pitch).
        readonly property real offset: off.value
        readonly property real displayOffset: {
            const v = off.value
            if (wrap)
                return v
            if (v < 0)
                return KitMotion.rubberBand(v, root.height)
            if (v > maxOffset)
                return maxOffset + KitMotion.rubberBand(v - maxOffset, root.height)
            return v
        }
        readonly property int virtualIndex: Math.round(displayOffset / pitch)
        property int current: 0
        readonly property bool moving: off.running || area.pressed
        property bool _user: false
        property bool _endHit: false
        objectName: "wheelColumn" + index
        width: root._widths[index] || 0
        height: root.height
        Accessible.role: Accessible.SpinBox
        Accessible.name: root._label(def, current)

        function wrapIndex(i) {
            if (count <= 0)
                return 0
            return wrap ? ((i % count) + count) % count : KitMotion.clamp(i, 0, count - 1)
        }
        function enabledAt(i) { return !root.isEnabled || root.isEnabled(index, wrapIndex(i)) }
        onVirtualIndexChanged: {
            const w = wrapIndex(virtualIndex)
            if (w === current)
                return
            current = w
            root._report(index, w)
            if (_user) {
                KitHaptics.selection(col)
                root.moved(index, w)
            }
        }
        onDisplayOffsetChanged: {
            if (wrap || _endHit || area.pressed)
                return
            if ((off.value < -1 || off.value > maxOffset + 1) && Math.abs(off.velocity) > 500) {
                _endHit = true
                KitHaptics.impact(KitHaptics.Light)
            }
        }
        Component.onCompleted: {
            const i = wrapIndex(def.index !== undefined ? def.index : 0)
            current = i
            off.snapTo(i * pitch)
            root._report(index, i)
            _ready = true
        }
        // A new definition (columns rebuilt) brings its `index` along, unless the person is
        // moving this drum right now.
        property bool _ready: false
        onDefChanged: {
            if (!_ready || area.pressed || (off.running && _user))
                return
            if (def.index !== undefined && wrapIndex(def.index) !== current)
                setIndex(def.index, root.visible)
            else if (!wrap && off.value > maxOffset)
                setIndex(count - 1, root.visible)
            else
                root._report(index, current)
        }

        function setIndex(i, animated) {
            if (count <= 0)
                return
            const target = wrapIndex(i)
            let v = target
            if (wrap) {
                // shortest way round from where the drum is
                const here = Math.round(off.value / pitch)
                let delta = (target - wrapIndex(here)) % count
                if (delta > count / 2)
                    delta -= count
                if (delta < -count / 2)
                    delta += count
                v = here + delta
            }
            _user = false
            if (animated && root.visible) {
                off.preset = KitMotion.wheelSnap
                off.animateTo(v * pitch, 0)
            } else {
                off.snapTo(v * pitch)
            }
        }
        function _settleOn(vi, velocity, fromFling) {
            if (!wrap)
                vi = KitMotion.clamp(vi, 0, count - 1)
            const target = vi * pitch
            const dist = target - off.value
            let preset = KitMotion.wheelSnap
            // A fling: a critically damped spring whose stiffness matches the release velocity
            // decays like friction and lands exactly on the row.
            if (fromFling && Math.abs(dist) > pitch / 2 && velocity * dist > 0) {
                const omega = KitMotion.clamp(Math.abs(velocity / dist), 4, 2 * Math.PI / 0.30)
                preset = { response: 2 * Math.PI / omega, dampingFraction: 1.0 }
            }
            off.preset = preset
            off.animateTo(target, velocity)
        }
        function _fling(v) {
            v = KitMotion.clamp(v, -6000, 6000)
            if (Math.abs(v) < 50) {
                _settleOn(Math.round(off.value / pitch), v, false)
                return
            }
            const natural = KitMotion.project(off.value, v, 0.996)
            _settleOn(Math.round(natural / pitch), v, true)
        }
        Connections {
            target: off
            function onSettled() {
                if (!col._user)
                    return
                if (!col.enabledAt(col.virtualIndex)) {
                    // never rest on a disabled row: nearest enabled one, either side
                    for (let d = 1; d < col.count; ++d) {
                        for (const s of [d, -d]) {
                            const vi = col.virtualIndex + s
                            if ((col.wrap || (vi >= 0 && vi < col.count)) && col.enabledAt(vi)) {
                                col._settleOn(vi, 0, false)
                                return
                            }
                        }
                    }
                    return
                }
                col._user = false
                root.settled(col.index, col.current)
            }
        }

        KitSpring {
            id: off
            preset: KitMotion.wheelSnap
            epsilon: 0.02
        }

        // ---- input
        MouseArea {
            id: area
            anchors.fill: parent
            preventStealing: true
            property real startOff
            property real pressY
            property bool dragging
            property bool wasMoving
            property var samples: []
            onPressed: (m) => {
                wasMoving = off.running
                off.stop()                       // the drum catches
                startOff = off.value
                pressY = m.y
                dragging = false
                samples = [{ t: Date.now(), y: m.y }]
                col._user = true
                col._endHit = false
            }
            onPositionChanged: (m) => {
                const dy = m.y - pressY
                if (!dragging && Math.abs(dy) > 4)
                    dragging = true
                if (!dragging)
                    return
                off.snapTo(startOff - dy)
                const now = Date.now()
                samples.push({ t: now, y: m.y })
                while (samples.length > 2 && now - samples[0].t > 100)
                    samples.shift()
            }
            onReleased: (m) => {
                if (dragging) {
                    const now = Date.now()
                    samples.push({ t: now, y: m.y })
                    const a = samples[0], b = samples[samples.length - 1]
                    const stale = samples.length >= 2 && now - samples[samples.length - 2].t > 80
                    const v = (b.t > a.t && !stale) ? (b.y - a.y) * 1000 / (b.t - a.t) : 0
                    col._fling(-v)
                    return
                }
                if (wasMoving) {
                    col._settleOn(Math.round(off.value / col.pitch), 0, false)
                    return
                }
                // tap: the row under the finger comes into the band
                const rel = KitMotion.clamp((m.y - root.height / 2) / root.drumRadius, -0.999, 0.999)
                const s = Math.asin(rel) * root.drumRadius
                const vi = Math.round((col.displayOffset + s) / col.pitch)
                if (!col.wrap && (vi < 0 || vi >= col.count)) {
                    col._settleOn(Math.round(off.value / col.pitch), 0, false)
                    return
                }
                col._settleOn(vi, 0, false)
                if (vi === col.virtualIndex && !off.running) {
                    col._user = false
                    root.settled(col.index, col.current)
                }
            }
            onCanceled: col._settleOn(Math.round(off.value / col.pitch), 0, false)
        }

        // ---- drawing: three layers, the band at full size, above and below at 0.9
        readonly property int _half: Math.ceil(root.drumRadius * Math.PI / 2 / pitch) + 1
        readonly property var _slots: {
            const out = []
            for (let k = -_half; k <= _half; ++k)
                out.push(k)
            return out
        }
        readonly property real _bandTop: (root.height - pitch) / 2
        WheelLayer { c: col; fromY: 0; toY: col._bandTop; factor: 0.9 }
        WheelLayer { c: col; fromY: col._bandTop; toY: col._bandTop + col.pitch; factor: 1.0; objectName: "wheelBandLayer" + col.index }
        WheelLayer { c: col; fromY: col._bandTop + col.pitch; toY: root.height; factor: 0.9 }

        KitText {
            visible: col.def.unit !== undefined
            x: col.width - col.unitWidth - 12 + 6
            y: col._bandTop + (col.pitch - height) / 2
            text: col.def.unit || ""
            font: KitTheme.body
            color: KitTheme.label
        }
    }

    component WheelLayer: Item {
        id: wl
        property Item c
        property real fromY
        property real toY
        property real factor
        // Copies of the column's state, so rows never read through a column being torn down.
        readonly property real pitch: c ? c.pitch : root.rowHeight
        readonly property real textWidth: c ? c.width - 24 - c.unitWidth : 0
        readonly property int baseIndex: c ? c.virtualIndex : 0
        readonly property real drawnOffset: c ? c.displayOffset : 0
        readonly property bool wraps: c ? c.wrap : false
        readonly property int count: c ? c.count : 0
        readonly property var def: c ? c.def : ({})
        readonly property string alignment: c ? c.alignment : "center"
        readonly property var slots: c ? c._slots : []
        function enabledAt(vi) { return c ? c.enabledAt(vi) : true }
        y: fromY
        width: c ? c.width : 0
        height: Math.max(0, toY - fromY)
        clip: true
        Repeater {
            model: wl.slots
            delegate: KitText {
                required property var modelData
                readonly property int vi: wl.baseIndex + modelData
                readonly property real angle: (vi * wl.pitch - wl.drawnOffset) / root.drumRadius
                readonly property bool exists: wl.wraps || (vi >= 0 && vi < wl.count)
                visible: exists && Math.abs(angle) < Math.PI / 2
                x: 12
                width: wl.textWidth
                height: wl.pitch
                y: root.height / 2 + root.drumRadius * Math.sin(angle) - wl.pitch / 2 - wl.fromY
                opacity: Math.pow(Math.max(0, Math.cos(angle)), 1.5)
                text: exists ? root._label(wl.def, vi) : ""
                font: root.font
                color: wl.enabledAt(vi) ? KitTheme.label : KitTheme.tertiaryLabel
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: wl.alignment === "right" ? Text.AlignRight
                                     : wl.alignment === "left" ? Text.AlignLeft : Text.AlignHCenter
                elide: Text.ElideNone
                transform: Scale {
                    origin.x: wl.alignment === "right" ? wl.textWidth
                              : wl.alignment === "left" ? 0 : wl.textWidth / 2
                    origin.y: wl.pitch / 2
                    xScale: wl.factor
                    yScale: wl.factor * Math.max(0, Math.cos(angle))
                }
            }
        }
    }
}
