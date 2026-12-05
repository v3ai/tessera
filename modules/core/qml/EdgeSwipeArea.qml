// EdgeSwipeArea — the system edge-gesture detector. OWNED BY CORE.
//
// Put it in a full-screen parent (it anchors itself to one edge of `parent`):
//
//   EdgeSwipeArea {
//       name: "controlcenter"; edge: EdgeSwipeArea.TopEdge
//       rangeStart: 0.6; rangeEnd: 1.0            // right part of the top edge
//       travel: 300                               // px for progress == 1
//       onMoved: panel.y = -h + distance          // follow the finger
//       onReleased: (velocity) => open = Motion.project(distance, velocity, 0.998) > travel / 2
//   }
//
// Coordinates: `distance` is measured INTO the screen from the edge
// (bottom edge: upward is positive), `lateral` ALONG the edge
// (bottom/top: right is positive; left/right edges: down is positive).
// Velocities are px/s in the same axes. Works with touch and mouse.
//
// Arbitration: while one exclusive area is active its `name` is in
// ShellState.activeGesture and every other exclusive area is disabled, so two
// system gestures never run at once. Any other module may also hold
// ShellState.activeGesture (e.g. "homedrag" while an icon is held) to keep all
// exclusive areas passive. Presses still reach items underneath
// (apps) until the drag threshold is crossed; then this area takes the grab
// and the app sees a cancel.
//
// Axis lock (`axisLock`): the area only claims a drag whose first movement lies
// in its axis cone (|along| > axisCone x |across|, 1.2); a drag along the edge
// is left to handlers underneath (rows, pagers), which never see a cancel. On by
// default for areas deeper than the system edge strips (e.g. a full-height
// unlock area); thin strips keep sideways freedom (home quick switch).
//
// Late start (`lateZone`): see the property. Travel counts from touch-down as always, so the
// finger is followed 1:1 including the stroke made before the claim.
//
// Velocity: the series starts at the press (the stroke before the claim counts) so a light graze
// has a slope; a stroke with no slope at all (<= Theme.edge.grazeMaxMs of contact) falls back to
// distance / time since the press.
// Velocity follows VelocityTracker: 100 ms window (up to 150 ms while fewer than
// 3 samples), 0 if the finger rested 80 ms before lifting, capped at 8000 pt/s.
// Samples carry the pointer event's own time (not the frame that delivers it),
// the release point is the last sample, and only a move of >= 4 pt back along
// the main axis (the one with more travel) restarts the series: the roll-off of
// a lifting finger keeps its flick (gesture spec 2.4). `now()` and `sampleTime`
// are on the same clock, for consumers that time the finger themselves.
//
// Position: `distance`, `lateral` and `position` follow the touch reports resampled to
// Theme.edge.resampleOffsetMs before the frame (TouchResampler; interpolated, extrapolated at most
// 8 ms), not the newest report, so an uneven report rate does not show as judder. The release point
// is the raw last report. Theme.edge.resample = false restores the newest report.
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
    property bool axisLock: vertical ? thickness > Math.max(Theme.edge.top, Theme.edge.bottom) : thickness > Theme.edge.side
    property real axisCone: 1.2
    // Follow the resampled finger position (see TouchResampler); false: the newest report.
    property bool resample: Theme.edge.resample
    // Late start (bottom edge only): extra depth above the strip where a press that is NOT
    // inside `thickness` may still become the swipe, if its first movement is a clear, quick
    // upward stroke (>= Theme.edge.lateMinDistance up at Theme.edge.lateMinSpeed or faster, i.e.
    // within Theme.edge.lateWindowMs of the press, sideways <= Theme.edge.lateSideRatio of it: up to
    // 70 degrees off vertical). Anything else (taps, slow or flat sideways drags) is rejected
    // and stays with the items underneath, which saw the press all along. A thumb sliding up from
    // the bezel is often first reported above the strip. 0 = off.
    property real lateZone: 0
    // Distance in px that maps to progress 1.0.
    property real travel: (vertical ? (parent ? parent.height : 800) : (parent ? parent.width : 400)) * 0.4

    readonly property bool active: handler.active && handler._live
    readonly property real distance: _distance
    readonly property real lateral: _lateral
    readonly property real progress: travel > 0 ? _distance / travel : 0
    readonly property real velocity: _velocity
    readonly property real lateralVelocity: _lateralVelocity
    // Event-clock time (ms) of the newest sample; now() is the same clock.
    readonly property real sampleTime: _sampleTime
    function now(): real { return tracker.now() }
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
    property real _sampleTime: 0
    property point _position: Qt.point(0, 0)
    property point _start: Qt.point(0, 0)
    property bool _canceled: false
    // The current press failed the axis lock: stay out of it until the finger lifts.
    property bool _rejected: false
    // The current press began in the late zone (above the strip): it needs a quick upward start.
    property bool _latePress: false
    property real _pressTime: 0
    // The late press has shown a bezel-swipe stroke: only now may the DragHandler claim it.
    property bool _lateGo: false
    // The DragHandler claimed the current press (the late-lift fallback must not run again).
    property bool _claimed: false
    readonly property real _lateDepth: edge === EdgeSwipeArea.BottomEdge ? Math.max(0, lateZone) : 0

    VelocityTracker {
        id: tracker
        eventTime: true
        reversalThreshold: 4
        minSamples: 3
    }
    // Finger-following position: the reports read at (frame time - Theme.edge.resampleOffsetMs),
    // so the content moves evenly although the panel's reports do not line up with the frames.
    // Velocity stays with `tracker` (raw reports). Theme.edge.resample = false: the newest report.
    TouchResampler {
        id: finger
        enabled: root.resample
        offsetMs: Theme.edge.resampleOffsetMs
        maxExtrapolationMs: Theme.edge.resampleMaxExtrapolationMs
    }

    readonly property real _edgeLength: parent ? (vertical ? parent.width : parent.height) : 0
    x: edge === EdgeSwipeArea.RightEdge ? (parent ? parent.width - thickness : 0)
       : (vertical ? _edgeLength * rangeStart : 0)
    y: edge === EdgeSwipeArea.BottomEdge ? (parent ? parent.height - thickness - _lateDepth : 0)
       : (vertical ? 0 : _edgeLength * rangeStart)
    width: vertical ? _edgeLength * (rangeEnd - rangeStart) : thickness
    height: vertical ? thickness + _lateDepth : _edgeLength * (rangeEnd - rangeStart)

    function _axes(dx: real, dy: real): list<real> {
        switch (edge) {
        case EdgeSwipeArea.BottomEdge: return [-dy, dx]
        case EdgeSwipeArea.TopEdge: return [dy, dx]
        case EdgeSwipeArea.LeftEdge: return [dx, dy]
        default: return [-dx, dy]
        }
    }

    function _update(first: bool): void {
        var c = handler.centroid
        // The claiming report is shown as it is (the card is under the finger when it starts).
        _sample(c.scenePosition.x, c.scenePosition.y, first)
    }

    // `raw`: the report as it is (the release point: the finger is where it lifted).
    function _sample(sx: real, sy: real, raw: bool): void {
        if (!parent)
            return
        var p = parent.mapFromItem(null, sx, sy)
        finger.addSample(p.x, p.y)
        if (!raw)
            p = finger.resampled()
        _position = p
        var a = _axes(p.x - _start.x, p.y - _start.y)
        _distance = a[0]
        _lateral = a[1]
        // Timestamped samples in edge axes (px/s); Qt's per-point velocity is
        // unreliable for synthesized/mouse input and never decays when the finger stops.
        tracker.addSample(a[0], a[1])
        _sampleTime = tracker.lastSampleTime()
        var v = tracker.velocity()
        _velocity = v.x
        _lateralVelocity = v.y
    }

    // The release point is a sample of its own (Qt does not report a move to
    // it), so the end of a flick between two frames still counts.
    function _releaseSample(): void {
        var sp = tracker.eventPointPosition(handler.centroid.id)
        if (parent && sp !== undefined) {
            var p = parent.mapFromItem(null, sp.x, sp.y)
            if (p.x !== _position.x || p.y !== _position.y) {
                _sample(sp.x, sp.y, true)
                moved()
                return
            }
        }
        // No newer point: the finger lifts where its last report was, not where the resampled
        // series had it a few ms before.
        var l = finger.latest()
        if (parent && finger.sampleCount > 0 && (l.x !== _position.x || l.y !== _position.y)) {
            _position = l
            var a = _axes(l.x - _start.x, l.y - _start.y)
            _distance = a[0]
            _lateral = a[1]
            moved()
        }
    }

    // Velocity at release: zero if the finger rested before lifting.
    function _releaseVelocity(): real {
        var v = tracker.releaseVelocity()
        // A stroke too short to give a slope (all its reports in one frame, or one report): the
        // distance since the press over the time since it, at least one touch report long.
        if (v.x === 0 && v.y === 0 && _distance > 0 && tracker.sampleCount >= 1 && tracker.idleMs() <= tracker.restMs) {
            var dt = tracker.lastSampleTime() - _pressTime
            if (dt <= Theme.edge.grazeMaxMs) {
                var d = Math.max(dt, Theme.edge.reportMs)
                v = Qt.point(_distance * 1000 / d, _lateral * 1000 / d)
            }
        }
        _lateralVelocity = v.y
        return v.x
    }

    // Is the movement since the press inside this area's axis cone?
    function _inCone(): bool {
        var c = handler.centroid
        var a = _axes(c.scenePosition.x - c.scenePressPosition.x, c.scenePosition.y - c.scenePressPosition.y)
        return Math.abs(a[0]) > axisCone * Math.abs(a[1])
    }

    // Has a late press shown a bezel-swipe stroke? Either lateMinDistance up, or (a light graze: the
    // finger leaves the glass after a short stroke) at least lateFastDistance up at lateFastSpeed or
    // more, measured from the press (a floor of one touch report on the elapsed time: a press and
    // its first move may carry the same timestamp).
    function _lateProven(up: real, dt: real): bool {
        if (up >= Theme.edge.lateMinDistance)
            return true
        return up >= Theme.edge.lateFastDistance
               && up * 1000 >= Theme.edge.lateFastSpeed * Math.max(dt, Theme.edge.reportMs)
    }

    // Late-start check for a press above the strip (`pt` is a handler point). `claiming`: the
    // drag is about to be taken, so the stroke must already be a clear upward one.
    // A bezel swipe is fast: lateMinDistance up within lateWindowMs of the press (event time);
    // slower (a scroll flick, a drag) is rejected and stays with the content.
    function _lateOk(pt: var, claiming: bool): bool {
        var l = _axes(pt.scenePosition.x - pt.scenePressPosition.x, pt.scenePosition.y - pt.scenePressPosition.y)
        var side = Math.abs(l[1])
        var dt = tracker.eventTimestamp() - _pressTime
        var inTime = dt <= Theme.edge.lateWindowMs
        if (_lateProven(l[0], dt))
            return inTime && side <= Theme.edge.lateSideRatio * l[0]
        if (claiming || !inTime)
            return false
        // Still short of the distance: sideways (or downward) movement is never a bezel swipe.
        return side < Theme.edge.dragThreshold || (l[0] > 0 && side <= Theme.edge.lateSideRatio * l[0])
    }

    // The late-start claim for a stroke that lifted before the DragHandler could take it (the
    // proof arrives with the last report): start, and release with the tracked velocity.
    function _lateClaimAtLift(scenePos: point): void {
        var sp = pressWatch.point.scenePressPosition
        _start = parent ? parent.mapFromItem(null, sp.x, sp.y) : Qt.point(0, 0)
        _canceled = false
        _velocity = 0
        _lateralVelocity = 0
        if (exclusive)
            ShellState.activeGesture = name
        handler._live = true
        finger.reset()
        _sample(scenePos.x, scenePos.y, true)
        started()
        handler._live = false
        if (exclusive && ShellState.activeGesture === name)
            ShellState.activeGesture = ""
        released(_velocity = _releaseVelocity())
    }

    // Axis lock: watches the press (passively) and rejects it as soon as its first threshold of
    // movement leaves the cone, before the DragHandler would claim it. Re-armed on every press/release.
    PointHandler {
        id: pressWatch
        enabled: root.enabled
        onActiveChanged: {
            // A late stroke proved itself on the very report before the finger lifted: the
            // DragHandler never got the next move to claim it. Run the gesture now, in one go.
            if (!active && root._lateGo && !root._rejected && !root._claimed && !handler.active && handler.enabled)
                root._lateClaimAtLift(point.scenePosition)
            root._rejected = false
            root._latePress = false
            root._lateGo = false
            root._claimed = false
            if (!active)
                return
            // The stroke starts at the press: it is the first sample of the velocity series (a light
            // graze reaches the claim with one or two reports, which alone give no speed).
            root._pressTime = tracker.eventTimestamp()
            tracker.reset()
            tracker.addSample(0, 0, root._pressTime)
            if (root._lateDepth > 0 && root.parent) {
                var p = root.parent.mapFromItem(null, point.scenePressPosition.x, point.scenePressPosition.y)
                root._latePress = root.parent.height - p.y > root.thickness
            }
        }
        onPointChanged: {
            if (!active || handler.active)
                return
            // Moves before the claim count for the velocity too (the claim no longer restarts it).
            var q = root._axes(point.scenePosition.x - point.scenePressPosition.x,
                               point.scenePosition.y - point.scenePressPosition.y)
            tracker.addSample(q[0], q[1])
            if (root._rejected)
                return
            if (root._latePress) {
                // The DragHandler sees each move before this one and must not claim a late press
                // that is not accepted (its grab would cancel the app underneath): its threshold
                // stays out of reach until the stroke has proven itself.
                if (!root._lateOk(point, false)) {
                    root._rejected = true
                    return
                }
                var l = root._axes(point.scenePosition.x - point.scenePressPosition.x,
                                   point.scenePosition.y - point.scenePressPosition.y)
                if (root._lateProven(l[0], tracker.eventTimestamp() - root._pressTime))
                    root._lateGo = true
            }
            if (!root.axisLock)
                return
            var a = root._axes(point.scenePosition.x - point.scenePressPosition.x,
                               point.scenePosition.y - point.scenePressPosition.y)
            if (Math.max(Math.abs(a[0]), Math.abs(a[1])) >= Theme.edge.dragThreshold
                    && Math.abs(a[0]) <= root.axisCone * Math.abs(a[1]))
                root._rejected = true
        }
    }

    DragHandler {
        id: handler
        target: null
        // Out of reach (not a huge number: Qt wraps those) until the late stroke is accepted.
        dragThreshold: root._latePress && !root._lateGo ? 1000 : Theme.edge.dragThreshold
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        // With the axis lock, only movement along the gesture axis counts towards the threshold.
        // A late press counts only its upward travel until it has proven itself; then both axes (a
        // one-axis DragHandler never claims a stroke more than 45 degrees off its axis, and a thumb
        // from the bezel may come in at up to Theme.edge.lateSideRatio).
        xAxis.enabled: !(root.axisLock && root.vertical) && (!root._latePress || root._lateGo)
        yAxis.enabled: !(root.axisLock && !root.vertical)
        enabled: root.enabled && !root._rejected && (!root.exclusive || ShellState.activeGesture === ""
                                                     || ShellState.activeGesture === root.name)
        property bool _live: false

        onActiveChanged: {
            if (active) {
                // pressWatch already proved the stroke in time (_lateGo); the claim comes one report
                // later, possibly past the window, and must not re-judge it: by now the grab is
                // taken and a reject would strand the touch. Backstop only for an unproven claim.
                if (root._latePress && !root._lateGo && !root._lateOk(centroid, true)) {
                    root._rejected = true
                    return
                }
                if (root.axisLock && !root._inCone()) {
                    // Diagonal or sideways: let the handlers underneath have this drag.
                    root._rejected = true
                    return
                }
                _live = true
                root._claimed = true
                var sp = centroid.scenePressPosition
                root._start = root.parent ? root.parent.mapFromItem(null, sp.x, sp.y) : Qt.point(0, 0)
                root._canceled = false
                root._velocity = 0
                root._lateralVelocity = 0
                if (root.exclusive)
                    ShellState.activeGesture = root.name
                // The position series starts at the press (the stroke before the claim counts).
                finger.reset()
                finger.addSample(root._start.x, root._start.y, root._pressTime)
                root._update(true)
                root.started()
            } else {
                if (!_live)
                    return
                if (!root._canceled)
                    root._releaseSample()
                _live = false
                if (root.exclusive && ShellState.activeGesture === root.name)
                    ShellState.activeGesture = ""
                if (root._canceled) {
                    root.canceled()
                } else {
                    root.released(root._velocity = root._releaseVelocity())
                }
            }
        }
        onCentroidChanged: {
            if (active && _live) {
                root._update(false)
                root.moved()
            }
        }
        onCanceled: root._canceled = true
    }
}
