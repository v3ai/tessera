// Stepper - minus / plus capsule. Objects "stepperMinus" and "stepperPlus" take the touches.
//   Stepper { from: 0; to: 10; value: 3; onValueModified: ... }
//
// The value changes on touch-down; holding a segment repeats (after 0.5 s every 0.1 s, after
// 2.5 s of holding every 0.05 s). Sliding off the segment or releasing stops it. At a limit the
// segment ignores presses unless `wraps` is set. Values are reals (integer callers keep working).
import QtQuick

Item {
    id: root
    property real from: 0
    property real to: 100
    property real value: 0
    property real step: 1
    property bool wraps: false
    property bool autorepeat: true
    readonly property bool pressed: minusArea.pressed || plusArea.pressed
    signal valueModified()
    signal editingFinished()

    implicitWidth: 94
    implicitHeight: 32
    opacity: enabled ? 1 : 0.4

    Accessible.role: Accessible.SpinBox
    Accessible.name: "Stepper"
    Accessible.description: String(value)

    readonly property bool atMin: !wraps && value <= from
    readonly property bool atMax: !wraps && value >= to

    function increase() { return _change(step) }
    function decrease() { return _change(-step) }

    // Returns true when the value changed.
    function _change(delta) {
        let v = value + delta
        if (wraps) {
            if (v > to + 1e-9)
                v = from
            else if (v < from - 1e-9)
                v = to
        }
        v = KitMotion.clamp(v, from, to)
        v = Number(v.toFixed(9))          // no 0.30000000000000004 from real steps
        if (v === value)
            return false
        value = v
        KitHaptics.selection(root)
        valueModified()
        return true
    }

    // Autorepeat: one timer, its interval shortens while the finger stays down.
    Timer {
        id: repeat
        property real direction: 0
        property real heldMs: 0
        interval: 500
        repeat: true
        onTriggered: {
            heldMs += interval
            if (!root._change(direction * root.step)) {
                stop()
                return
            }
            interval = heldMs >= 2500 ? 50 : 100
        }
    }
    function _press(direction) {
        if (direction < 0 ? atMin : atMax)
            return false
        _change(direction * step)
        if (autorepeat) {
            repeat.direction = direction
            repeat.heldMs = 0
            repeat.interval = 500
            repeat.restart()
        }
        return true
    }
    function _release() {
        repeat.stop()
        editingFinished()
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: KitTheme.controlFill
    }
    Rectangle {
        anchors.centerIn: parent
        width: KitTheme.hairline * 2
        height: 18
        color: KitTheme.separator
    }

    Item {
        id: minusSeg
        objectName: "stepperMinus"
        width: root.width / 2
        height: root.height
        Accessible.role: Accessible.Button
        Accessible.name: "Decrease"
        Rectangle {
            anchors.fill: parent
            topLeftRadius: root.height / 2
            bottomLeftRadius: root.height / 2
            color: KitTheme.pressedFill
            opacity: minusArea.pressed && minusArea.containsMouse && !root.atMin ? 1 : 0
        }
        KitIcon {
            anchors.centerIn: parent
            name: "minus"
            size: 16
            strokeWidth: 2.4
            color: root.atMin ? KitTheme.tertiaryLabel : KitTheme.label
        }
        MouseArea {
            id: minusArea
            anchors.fill: parent
            // Hit area padded to the 44 pt minimum.
            anchors.topMargin: -Math.max(0, (KitTheme.minHit - root.height) / 2)
            anchors.bottomMargin: anchors.topMargin
            enabled: root.enabled
            onPressed: root._press(-1)          // at a limit: swallowed, no highlight
            onReleased: root._release()
            onCanceled: repeat.stop()
            onContainsMouseChanged: if (!containsMouse) repeat.stop()
        }
    }
    Item {
        id: plusSeg
        objectName: "stepperPlus"
        x: root.width / 2
        width: root.width / 2
        height: root.height
        Accessible.role: Accessible.Button
        Accessible.name: "Increase"
        Rectangle {
            anchors.fill: parent
            topRightRadius: root.height / 2
            bottomRightRadius: root.height / 2
            color: KitTheme.pressedFill
            opacity: plusArea.pressed && plusArea.containsMouse && !root.atMax ? 1 : 0
        }
        KitIcon {
            anchors.centerIn: parent
            name: "plus"
            size: 16
            strokeWidth: 2.4
            color: root.atMax ? KitTheme.tertiaryLabel : KitTheme.label
        }
        MouseArea {
            id: plusArea
            anchors.fill: parent
            anchors.topMargin: -Math.max(0, (KitTheme.minHit - root.height) / 2)
            anchors.bottomMargin: anchors.topMargin
            enabled: root.enabled
            onPressed: root._press(1)
            onReleased: root._release()
            onCanceled: repeat.stop()
            onContainsMouseChanged: if (!containsMouse) repeat.stop()
        }
    }
}
