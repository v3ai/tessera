// Slider - continuous or stepped value picker.
//   Slider { from: 0; to: 100; stepSize: 5; value: 40; onMoved: console.log(value) }
//
// Only the thumb (plus 12 pt each side) starts a drag, and the drag is relative: the offset
// between finger and thumb centre at touch-down is kept. `jumpToTap: true` (media scrubbers,
// volume) makes a touch on the track spring the thumb there and continue the drag from it.
// Inside a vertical Flickable the first 10 pt decide: mostly vertical hands the touch to the list.
// A fast release keeps the thumb moving (momentum) until it stops or meets an end.
// Programmatic value changes animate and emit nothing. Signals: moved() while the user changes
// the value, valueModified() (same, for "changed by the user" listeners), released() at the end.
import QtQuick

Item {
    id: root
    property real from: 0
    property real to: 1
    property real value: 0
    property real stepSize: 0            // 0 = continuous
    property color tint: KitTheme.accent
    property bool enabled: true
    // Kit default stays true while apps migrate (docs/core-requests/kit.md); the spec default is false.
    property bool jumpToTap: true
    property bool momentum: true
    property real neutralValue: NaN       // fill runs from here to the thumb (e.g. 0 on a -1..1 range)
    property string minIcon               // KitIcon names drawn before / after the track
    property string maxIcon
    property int ticks: 0                 // explicit tick count (>= 2); stepped sliders get one per step
    readonly property bool pressed: mouse.pressed && mouse._tracking
    readonly property real position: to > from ? KitMotion.clamp((value - from) / (to - from), 0, 1) : 0
    readonly property int tickCount: ticks >= 2 ? ticks
        : (stepSize > 0 && (to - from) / stepSize <= 20 ? Math.round((to - from) / stepSize) + 1 : 0)
    signal moved()
    signal valueModified()
    signal released()

    implicitWidth: 240
    implicitHeight: 44
    opacity: enabled ? 1 : 0.4

    Accessible.role: Accessible.Slider
    Accessible.name: "Slider"
    Accessible.description: String(value)
    Accessible.onIncreaseAction: _userSet(value + (stepSize > 0 ? stepSize : (to - from) / 10), true)
    Accessible.onDecreaseAction: _userSet(value - (stepSize > 0 ? stepSize : (to - from) / 10), true)

    // ---- geometry
    readonly property real _iconBox: 17
    readonly property real _left: minIcon !== "" ? _iconBox + 10 : 0
    readonly property real _right: width - (maxIcon !== "" ? _iconBox + 10 : 0)
    readonly property real _thumbW: 38
    readonly property real _thumbH: 24
    readonly property real _travel: Math.max(1, _right - _left - _thumbW)
    // Displayed position (0..1): follows the finger while dragging, springs otherwise.
    readonly property real _pos: KitMotion.clamp(vis.value, 0, 1)
    readonly property real _thumbCenter: _left + _thumbW / 2 + _pos * _travel

    function _snap(v) {
        v = KitMotion.clamp(v, from, to)
        return stepSize > 0 ? Number((from + Math.round((v - from) / stepSize) * stepSize).toFixed(9)) : v
    }
    function _valueAt(pos) { return from + KitMotion.clamp(pos, 0, 1) * (to - from) }
    function _posOf(v) { return to > from ? KitMotion.clamp((v - from) / (to - from), 0, 1) : 0 }

    // Sets the value as the user; returns true when it changed.
    property bool _internal: false
    function _userSet(v, animate) {
        v = _snap(v)
        if (v === value)
            return false
        _internal = true
        value = v
        _internal = false
        if (stepSize > 0)
            KitHaptics.selection(root)
        if (animate) {
            vis.preset = KitMotion.thumb
            vis.animateTo(_posOf(v))
        }
        moved()
        valueModified()
        return true
    }

    property bool _ready: false
    onValueChanged: {
        if (_internal)
            return
        if (!_ready) {                      // initial values: no animation at creation
            vis.snapTo(_posOf(value))
            return
        }
        // Programmatic change: animate the thumb (no signal, no haptic).
        momentumAnim.running = false
        if (!mouse.pressed) {
            vis.preset = KitMotion.progress
            vis.animateTo(_posOf(value))
        }
    }
    onFromChanged: vis.snapTo(_posOf(value))
    onToChanged: vis.snapTo(_posOf(value))
    Component.onCompleted: { vis.snapTo(_posOf(value)); _ready = true }

    KitSpring { id: vis; epsilon: 0.0005; preset: KitMotion.progress }
    // Lens: 0 = resting thumb, 1 = swollen translucent lens while pressed.
    KitSpring { id: lens; epsilon: 0.0005; preset: KitMotion.lens }
    // Horizontal squash when momentum meets an end (1 = none).
    KitSpring { id: squash; value: 1; epsilon: 0.0005; preset: KitMotion.lens }

    // ---- momentum after a fast release (continuous sliders): the thumb glides to the
    // projected position (deceleration 0.995) on a critically damped spring seeded with the
    // finger's velocity; the value follows it. Meeting an end squashes the lens.
    QtObject {
        id: momentumAnim
        property bool running: false
        property bool hitEnd: false
        function start(target, velocity) {
            hitEnd = false
            running = true
            vis.preset = ({ response: 0.55, dampingFraction: 1.0 })
            vis.animateTo(target, velocity)
        }
    }
    Connections {
        target: vis
        enabled: momentumAnim.running
        function onValueChanged() {
            const p = KitMotion.clamp(vis.value, 0, 1)
            root._userSet(root._valueAt(p), false)
            if (!momentumAnim.hitEnd && (p <= 0.0005 || p >= 0.9995) && Math.abs(vis.velocity) > 0.05) {
                momentumAnim.hitEnd = true
                squash.snapTo(0.85)
                squash.animateTo(1, 0)
                KitHaptics.impact(KitHaptics.Light)
            }
        }
        function onSettled() {
            momentumAnim.running = false
            root.released()
        }
    }

    // ---- min / max images
    KitIcon {
        visible: root.minIcon !== ""
        name: root.minIcon !== "" ? root.minIcon : "info"
        size: root._iconBox
        anchors.verticalCenter: parent.verticalCenter
        color: KitTheme.secondaryLabel
    }
    KitIcon {
        visible: root.maxIcon !== ""
        name: root.maxIcon !== "" ? root.maxIcon : "info"
        size: root._iconBox
        x: root.width - width
        anchors.verticalCenter: parent.verticalCenter
        color: KitTheme.secondaryLabel
    }

    // ---- track
    Rectangle {
        id: groove
        objectName: "sliderTrack"
        x: root._left + root._thumbW / 2 - height / 2
        width: root._travel + height
        anchors.verticalCenter: parent.verticalCenter
        height: 6
        radius: height / 2
        color: KitTheme.fill
        // Minimum track: from the start (or the neutral value) to the thumb.
        Rectangle {
            readonly property real a: isNaN(root.neutralValue) ? 0 : root._posOf(root.neutralValue) * root._travel
            readonly property real b: root._pos * root._travel
            objectName: "sliderFill"
            x: Math.min(a, b)
            width: Math.abs(b - a) + parent.height
            height: parent.height
            radius: parent.radius
            color: root.tint
        }
        Repeater {
            objectName: "sliderTicks"
            model: root.tickCount
            delegate: Rectangle {
                required property int index
                readonly property real p: index / Math.max(1, root.tickCount - 1)
                x: groove.height / 2 + p * root._travel - width / 2
                y: (groove.height - height) / 2
                width: 4
                height: 4
                radius: width / 2
                color: p <= root._pos ? Qt.rgba(1, 1, 1, 0.6) : KitTheme.tertiaryLabel
            }
        }
    }

    // ---- thumb (a capsule that swells into a lens while pressed)
    Item {
        id: thumbBox
        objectName: "sliderThumb"
        width: root._thumbW
        height: root._thumbH
        x: root._thumbCenter - width / 2
        anchors.verticalCenter: parent.verticalCenter
        scale: KitMotion.reduced ? 1 : 1 + 0.5 * lens.value
        transform: Scale {
            origin.x: thumbBox.width / 2
            origin.y: thumbBox.height / 2
            xScale: squash.value
            yScale: 1 / Math.sqrt(Math.max(0.5, squash.value))
        }
        KitShadow {
            anchors.fill: parent
            radius: height / 2
            opacity: 1 - KitMotion.clamp(lens.value, 0, 1)
        }
        Rectangle {
            id: thumb
            anchors.fill: parent
            radius: height / 2
            readonly property real lensAlpha: GraphicsInfo.api === GraphicsInfo.Software ? 0.7 : 0.35
            color: Qt.rgba(1, 1, 1, 1 - (1 - lensAlpha) * KitMotion.clamp(lens.value, 0, 1))
            border.width: lens.value > 0.05 ? 1 : (KitTheme.highContrast ? 1 : 0)
            border.color: Qt.rgba(1, 1, 1, 0.9)
            antialiasing: true
        }
    }

    // ---- input
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        preventStealing: false
        property bool _tracking: false
        property bool _decided: false
        property real _pressX: 0
        property real _pressY: 0
        property real _offset: 0           // finger - thumb centre at touch-down
        property real _startValue: 0
        property bool _atEnd: false
        property real _lastMove: 0

        function _posForFinger(mx) {
            return (mx - _offset - root._left - root._thumbW / 2) / root._travel
        }
        function _track(mx) {
            _lastMove = Date.now()
            let p = KitMotion.clamp(_posForFinger(mx), 0, 1)
            vis.snapTo(p)
            const changed = root._userSet(root._valueAt(p), false)
            const atEnd = p <= 0 || p >= 1
            if (atEnd && !_atEnd && changed)
                KitHaptics.impact(KitHaptics.Light)
            _atEnd = atEnd
            if (root.stepSize > 0)
                settle.restart()
        }

        onPressed: (m) => {
            momentumAnim.running = false
            _decided = false
            _atEnd = false
            _lastMove = 0
            _pressX = m.x
            _pressY = m.y
            _startValue = root.value
            const onThumb = Math.abs(m.x - root._thumbCenter) <= root._thumbW / 2 + 12
            if (onThumb) {
                _offset = m.x - root._thumbCenter
            } else if (root.jumpToTap) {
                _offset = 0
                const p = KitMotion.clamp(_posForFinger(m.x), 0, 1)
                vis.stop()
                root._userSet(root._valueAt(p), false)
                vis.preset = KitMotion.thumb
                vis.animateTo(root.stepSize > 0 ? root._posOf(root.value) : p)
            } else {
                m.accepted = false          // a touch on the track does nothing
                return
            }
            _tracking = true
            lens.animateTo(1, 0)
        }
        onPositionChanged: (m) => {
            if (!_tracking)
                return
            const dx = m.x - _pressX
            const dy = m.y - _pressY
            if (!_decided && Math.max(Math.abs(dx), Math.abs(dy)) >= KitTheme.hysteresis) {
                _decided = true
                if (Math.abs(dy) > Math.abs(dx)) {
                    // Vertical: leave it to the surrounding list; undo what the finger did.
                    _cancel()
                    return
                }
                preventStealing = true
            }
            _track(m.x)
        }
        onReleased: (m) => {
            if (!_tracking)
                return
            _finish()
        }
        onCanceled: if (_tracking) _cancel()

        function _cancel() {
            _tracking = false
            preventStealing = false
            settle.stop()
            lens.animateTo(0, 0)
            if (root.value !== _startValue)
                root._userSet(_startValue, true)
        }
        function _finish() {
            _tracking = false
            preventStealing = false
            settle.stop()
            lens.animateTo(0, 0)
            // A finger that rested before lifting has no velocity left.
            const fresh = Date.now() - _lastMove < 80
            const pv = fresh ? vis.velocity : 0              // position units/s
            const v = pv * root._travel                      // pt/s
            if (root.stepSize > 0) {
                // Project to the nearest step and settle there with the release velocity
                // (a tap without a drag keeps the step it already chose).
                if (_decided)
                    root._userSet(root._valueAt(KitMotion.project(vis.value, pv, 0.995)), false)
                vis.preset = KitMotion.thumb
                vis.animateTo(root._posOf(root.value), pv)
                root.released()
            } else if (root.momentum && _decided && Math.abs(v) > 300) {
                const cv = Math.max(-6000, Math.min(6000, v)) / root._travel
                momentumAnim.start(KitMotion.clamp(KitMotion.project(vis.value, cv, 0.995), 0, 1), cv)
            } else {
                vis.stop()
                root.released()
            }
        }
    }
    // Stepped sliders: the thumb follows the finger, and settles on the step when it rests 80 ms.
    Timer {
        id: settle
        interval: 80
        onTriggered: {
            vis.preset = KitMotion.thumb
            vis.animateTo(root._posOf(root.value), 0)
        }
    }
}
