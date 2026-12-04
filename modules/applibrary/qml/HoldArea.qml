// HoldArea - tap, touch-and-hold and hold-then-drag on one library icon or list row.
// Before the hold a vertical move belongs to the scrolling view; after the hold the area keeps
// the finger and a move of `dragThreshold` turns into a drag-out (scene coordinates).
import QtQuick

MouseArea {
    id: root
    signal tapped()
    signal held()
    signal dragStarted(point scenePoint)
    signal dragMoved(point scenePoint)
    signal dragEnded()

    readonly property bool holding: _held && pressed
    readonly property bool draggingOut: _dragging
    // Local tokens (spec 10.6): hold time and the move that starts a drag after the hold.
    readonly property int holdMs: 500
    readonly property real dragThreshold: 10

    property bool _held: false
    property bool _dragging: false
    property point _start: Qt.point(0, 0)

    pressAndHoldInterval: holdMs
    // `_held` survives the release so a click after a hold is not taken as a tap.
    function _reset(): void { _dragging = false; preventStealing = false }
    onPressed: (m) => { _reset(); _held = false; _start = Qt.point(m.x, m.y) }
    onPressAndHold: { _held = true; preventStealing = true; root.held() }
    onPositionChanged: (m) => {
        if (!_held) return
        const p = mapToItem(null, m.x, m.y)
        if (_dragging) root.dragMoved(p)
        else if (Math.hypot(m.x - _start.x, m.y - _start.y) >= dragThreshold) { _dragging = true; root.dragStarted(p) }
    }
    onReleased: { const d = _dragging; _reset(); if (d) root.dragEnded() }
    onCanceled: { const d = _dragging; _reset(); if (d) root.dragEnded() }
    onClicked: if (!_held) root.tapped()
}
