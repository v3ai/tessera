// Toggle - on/off switch: a 64 x 28 capsule track with a 39 x 24 capsule knob.
//   Toggle { checked: true; onToggled: console.log(checked) }
//
// Tap flips the value on release. Pressing swells the knob into a translucent lens; dragging moves
// it 1:1 (rubber-banded past the ends, stretched by its speed) and release goes to the side the
// projected position lies on, carrying the finger's velocity. The track colour follows the knob.
// A mostly vertical move inside the first 10 pt hands the touch to the surrounding list.
// toggled() and a light impact only when the value actually changes; programmatic changes
// animate silently. `classic: true` (or KitTheme.classicSwitch) draws the older 51 x 31 switch.
import QtQuick

Item {
    id: root
    property bool checked: false
    property bool enabled: true
    property color tint: KitTheme.switchOn
    property bool classic: KitTheme.classicSwitch
    readonly property bool pressed: mouse.pressed
    signal toggled()

    implicitWidth: classic ? 51 : 64
    implicitHeight: classic ? 31 : 28
    opacity: enabled ? 1 : 0.4
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onToggleAction: if (enabled) _setChecked(!checked, 0, true)
    Accessible.onPressAction: if (enabled) _setChecked(!checked, 0, true)

    readonly property real _inset: 2
    readonly property real _knobW: classic ? 27 : 39
    readonly property real _knobH: height - 2 * _inset
    readonly property real _travel: Math.max(1, width - _knobW - 2 * _inset)

    // knob position: 0 = off, 1 = on (beyond while rubber-banding)
    KitSpring { id: pos; epsilon: 0.0005; preset: KitMotion.thumb }
    // lens: 0 = resting knob, 1 = swollen translucent lens
    KitSpring { id: lens; epsilon: 0.0005; preset: KitMotion.lens }
    property real _stretch: 1                 // horizontal stretch while moving fast
    Behavior on _stretch { enabled: !mouse.dragging; KitSpringBehavior { preset: KitMotion.lens } }

    property bool _ready: false
    property bool _internal: false
    Component.onCompleted: {
        pos.snapTo(checked ? 1 : 0)
        _ready = true
    }
    onCheckedChanged: {
        if (!_ready || _internal)
            return
        pos.preset = KitMotion.present             // programmatic: no bounce, no haptic, no signal
        pos.animateTo(checked ? 1 : 0, 0)
    }
    function _setChecked(on, velocity, notify) {
        pos.preset = KitMotion.thumb
        pos.animateTo(on ? 1 : 0, velocity)
        if (on === checked)
            return
        _internal = true
        checked = on
        _internal = false
        if (notify) {
            KitHaptics.impact(KitHaptics.Light)
            toggled()
        }
    }

    // ---- track
    readonly property real _progress: KitMotion.clamp(pos.value, 0, 1)
    readonly property color _off: KitTheme.fill
    Rectangle {
        id: track
        objectName: "toggleTrack"
        anchors.fill: parent
        radius: height / 2
        color: Qt.rgba(KitMotion.mix(root._off.r, root.tint.r, root._progress),
                       KitMotion.mix(root._off.g, root.tint.g, root._progress),
                       KitMotion.mix(root._off.b, root.tint.b, root._progress),
                       KitMotion.mix(root._off.a, root.tint.a, root._progress))
    }

    // ---- knob
    Item {
        id: knob
        objectName: "toggleKnob"
        width: root._knobW
        height: root._knobH
        y: root._inset
        x: root._inset + root._travel * pos.value
        readonly property real lensScale: KitMotion.reduced || root.classic ? 1 : 1 + 0.35 * lens.value
        scale: lensScale
        transform: Scale {
            origin.x: knob.width / 2
            origin.y: knob.height / 2
            xScale: root._stretch
            yScale: 1 / Math.sqrt(root._stretch)
        }
        KitShadow {
            anchors.fill: parent
            radius: height / 2
            opacity: 1 - KitMotion.clamp(lens.value, 0, 1)
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            readonly property real lensAlpha: GraphicsInfo.api === GraphicsInfo.Software ? 0.7 : 0.35
            readonly property real l: root.classic ? 0 : KitMotion.clamp(lens.value, 0, 1)
            color: Qt.rgba(KitTheme.thumbColor.r, KitTheme.thumbColor.g, KitTheme.thumbColor.b, 1 - (1 - lensAlpha) * l)
            border.width: l > 0.05 ? 1 : (KitTheme.highContrast ? 1 : 0)
            border.color: Qt.rgba(1, 1, 1, 0.9)
            antialiasing: true
        }
    }

    // ---- input: the whole switch plus 8 pt each side, at least 44 pt tall
    MouseArea {
        id: mouse
        x: -8
        y: Math.min(0, (root.height - 44) / 2)
        width: root.width + 16
        height: Math.max(44, root.height)
        enabled: root.enabled
        preventStealing: false
        property real pressX
        property real pressY
        property real startPos
        property bool decided: false
        property bool dragging: false
        property bool onKnob: false
        property var samples: []
        function vx() {
            if (samples.length < 2)
                return 0
            const a = samples[0], b = samples[samples.length - 1]
            if (b.t <= a.t || Date.now() - b.t > 80)
                return 0
            return (b.x - a.x) * 1000 / (b.t - a.t)
        }
        onPressed: (m) => {
            pressX = m.x
            pressY = m.y
            decided = false
            dragging = false
            pos.stop()
            startPos = pos.value
            const kx = m.x + x - knob.x
            onKnob = kx >= -4 && kx <= knob.width + 4
            samples = [{ t: Date.now(), x: m.x }]
            lens.animateTo(1, 0)
        }
        onPositionChanged: (m) => {
            const dx = m.x - pressX, dy = m.y - pressY
            if (!decided && Math.max(Math.abs(dx), Math.abs(dy)) > KitTheme.hysteresis) {
                decided = true
                if (Math.abs(dy) > Math.abs(dx)) {
                    // vertical: let the list scroll, the switch returns to rest
                    dragging = false
                    root._stretch = 1
                    lens.animateTo(0, 0)
                    pos.preset = KitMotion.thumb
                    pos.animateTo(root.checked ? 1 : 0, 0)
                    return
                }
                preventStealing = true
                dragging = true
            }
            if (!decided && onKnob && Math.abs(dx) > 0)
                dragging = true
            if (!dragging || (decided && !preventStealing))
                return
            let p = startPos + dx / root._travel
            if (p < 0)
                p = -KitMotion.rubberBand(-p * root._travel, 12) / root._travel
            else if (p > 1)
                p = 1 + KitMotion.rubberBand((p - 1) * root._travel, 12) / root._travel
            pos.snapTo(p)
            const now = Date.now()
            samples.push({ t: now, x: m.x })
            while (samples.length > 2 && now - samples[0].t > 100)
                samples.shift()
            if (!KitMotion.reduced)
                root._stretch = 1 + Math.min(0.20, Math.abs(vx()) / 4000)
        }
        onReleased: (m) => {
            const wasVerticalHandOff = decided && !preventStealing
            preventStealing = false
            lens.animateTo(0, 0)
            root._stretch = 1
            if (wasVerticalHandOff)
                return
            if (!decided) {
                root._setChecked(!root.checked, 0, true)          // tap: flips on release
                return
            }
            const v = vx() / root._travel                          // progress units per second
            const projected = KitMotion.project(pos.value, v, 0.99)
            root._setChecked(projected > 0.5, v, true)
        }
        onCanceled: {
            preventStealing = false
            lens.animateTo(0, 0)
            root._stretch = 1
            pos.preset = KitMotion.thumb
            pos.animateTo(root.checked ? 1 : 0, 0)
        }
    }
}
