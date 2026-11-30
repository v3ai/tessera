// EdgeSwipeArea — the system edge-gesture detector. OWNED BY CORE.
//
// Put it in a full-screen parent (it anchors itself to one edge of `parent`):
//
//   EdgeSwipeArea {
//       name: "controlcenter"; edge: EdgeSwipeArea.TopEdge
//       rangeStart: 0.6; rangeEnd: 1.0            // right part of the top edge
//       travel: 300                               // px for progress == 1
//       onMoved: panel.y = -h + distance          // follow the finger
//       onReleased: (velocity) => open = Motion.project(distance, velocity) > travel / 2
//   }
//
// Coordinates: `distance` is measured INTO the screen from the edge
// (bottom edge: upward is positive), `lateral` ALONG the edge
// (bottom/top: right is positive; left/right edges: down is positive).
// Velocities are px/s in the same axes. Works with touch and mouse.
//
// Arbitration: while one exclusive area is active its `name` is in
// ShellState.activeGesture and every other exclusive area is disabled, so two
// system gestures never run at once. Presses still reach items underneath
// (apps) until the drag threshold is crossed; then this area takes the grab
// and the app sees a cancel.
import QtQuick

Item {
    id: root

    // NB: values must not be called Top/Bottom/Left/Right: Item's inherited
    // TransformOrigin enum would shadow them (EdgeSwipeArea.BottomEdge == 7).
    enum Edge { TopEdge, BottomEdge, LeftEdge, RightEdge }

    property int edge: EdgeSwipeArea.BottomEdge
    property string name: "edge-" + edge
    property bool exclusive: true
    readonly property bool vertical: edge === EdgeSwipeArea.TopEdge || edge === EdgeSwipeArea.BottomEdge
    // Strip thickness and the portion of the edge it covers (fractions of the edge length).
    property real thickness: edge === EdgeSwipeArea.BottomEdge ? Theme.edge.bottom
                             : edge === EdgeSwipeArea.TopEdge ? Theme.edge.top : Theme.edge.side
    property real rangeStart: 0.0
    property real rangeEnd: 1.0
    // Distance in px that maps to progress 1.0.
    property real travel: (vertical ? (parent ? parent.height : 800) : (parent ? parent.width : 400)) * 0.4

    readonly property bool active: handler.active
    readonly property real distance: _distance
    readonly property real lateral: _lateral
    readonly property real progress: travel > 0 ? _distance / travel : 0
    readonly property real velocity: _velocity
    readonly property real lateralVelocity: _lateralVelocity
    // Current and press positions in parent coordinates.
    readonly property point position: _position
    readonly property point startPosition: _start

    signal started()
    signal moved()
    signal released(real velocity)
    signal canceled()

    property real _distance: 0
    property real _lateral: 0
    property real _velocity: 0
    property real _lateralVelocity: 0
    property point _position: Qt.point(0, 0)
    property point _start: Qt.point(0, 0)
    property bool _canceled: false
    property point _lastPos: Qt.point(0, 0)
    property real _lastT: 0

    readonly property real _edgeLength: parent ? (vertical ? parent.width : parent.height) : 0
    x: edge === EdgeSwipeArea.RightEdge ? (parent ? parent.width - thickness : 0)
       : (vertical ? _edgeLength * rangeStart : 0)
    y: edge === EdgeSwipeArea.BottomEdge ? (parent ? parent.height - thickness : 0)
       : (vertical ? 0 : _edgeLength * rangeStart)
    width: vertical ? _edgeLength * (rangeEnd - rangeStart) : thickness
    height: vertical ? thickness : _edgeLength * (rangeEnd - rangeStart)

    function _axes(dx, dy) {
        switch (edge) {
        case EdgeSwipeArea.BottomEdge: return [-dy, dx]
        case EdgeSwipeArea.TopEdge: return [dy, dx]
        case EdgeSwipeArea.LeftEdge: return [dx, dy]
        default: return [-dx, dy]
        }
    }

    function _update() {
        if (!parent)
            return
        var c = handler.centroid
        var p = parent.mapFromItem(null, c.scenePosition.x, c.scenePosition.y)
        _position = p
        var a = _axes(p.x - _start.x, p.y - _start.y)
        _distance = a[0]
        _lateral = a[1]
        // Own velocity estimate from timestamped samples (px/s). Qt's per-point
        // velocity is unreliable for synthesized/mouse input and never decays
        // when the finger stops.
        var now = Date.now()
        var dt = (now - _lastT) / 1000
        if (dt > 0.002) {
            var v = _axes((p.x - _lastPos.x) / dt, (p.y - _lastPos.y) / dt)
            var keep = dt > 0.1 ? 0 : 0.4 // a pause resets the estimate
            _velocity = (1 - keep) * v[0] + keep * _velocity
            _lateralVelocity = (1 - keep) * v[1] + keep * _lateralVelocity
            _lastPos = p
            _lastT = now
        }
    }

    // Velocity at release: zero if the finger rested before lifting.
    function _releaseVelocity() {
        return (Date.now() - _lastT) > 80 ? 0 : _velocity
    }

    DragHandler {
        id: handler
        target: null
        dragThreshold: Theme.edge.dragThreshold
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        enabled: root.enabled && (!root.exclusive || ShellState.activeGesture === ""
                                  || ShellState.activeGesture === root.name)

        onActiveChanged: {
            if (active) {
                var sp = centroid.scenePressPosition
                root._start = root.parent ? root.parent.mapFromItem(null, sp.x, sp.y) : Qt.point(0, 0)
                root._canceled = false
                root._velocity = 0
                root._lateralVelocity = 0
                root._lastPos = root._start
                root._lastT = Date.now()
                if (root.exclusive)
                    ShellState.activeGesture = root.name
                root._update()
                root.started()
            } else {
                if (root.exclusive && ShellState.activeGesture === root.name)
                    ShellState.activeGesture = ""
                if (root._canceled)
                    root.canceled()
                else
                    root.released(root._velocity = root._releaseVelocity())
            }
        }
        onCentroidChanged: {
            if (active) {
                root._update()
                root.moved()
            }
        }
        onCanceled: root._canceled = true
    }
}
