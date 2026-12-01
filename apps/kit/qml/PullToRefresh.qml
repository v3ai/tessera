// PullToRefresh - spinner above a Flickable; pull the content down past the threshold.
//   PullToRefresh { flickable: list; onRefresh: { fetch(); refreshing = true } }
//   ...later: refreshing = false
// Place it as a sibling of the Flickable (e.g. in the same Page); it positions itself.
//
// The spinner's ticks appear one by one while pulling; the refresh starts as soon as the pull
// reaches `threshold`, with the finger still down (light haptic, one trigger per pull). While
// `refreshing`, the content of a Page's flickable is held `KitTheme.refreshHoldHeight` down so the
// spinner stays visible above the large title; `refreshing = false` fades the spinner and the
// content springs back (only if it is still in the held region). Flickables outside a Page are
// not held (their topMargin may be the app's), unless `hold: true`.
import QtQuick

Item {
    id: root
    property Flickable flickable
    property bool refreshing: false
    property real threshold: 80
    property color color: KitTheme.secondaryLabel
    // Hold the content open while refreshing (default: when the flickable belongs to a Page).
    property bool hold: _page !== null
    signal refresh()

    readonly property Item _page: _findPage(flickable)
    // Scroll offset from the resting position, excluding the hold (negative = pulled down).
    // Updated from change signals, not a binding: the hold spring can tick synchronously while
    // the spinner's properties are being written, and a bound offset re-entered those bindings
    // (binding loops on the spinner's opacity / visible).
    property real _s: 0
    function _updateS() {
        const f = flickable
        _s = f ? f.contentY - f.originY + f.topMargin - _hold : 0
    }
    onFlickableChanged: _updateS()
    on_HoldChanged: _updateS()
    Connections {
        target: root.flickable
        function onContentYChanged() { root._updateS() }
        function onOriginYChanged() { root._updateS() }
        function onTopMarginChanged() { root._updateS() }
    }
    // Distance the content is pulled below its resting top edge.
    readonly property real pull: Math.max(0, -_s)
    readonly property real progress: KitMotion.clamp(pull / threshold, 0, 1)
    // Top of the gap a pull opens: below the bar on a Page, else the content's resting top.
    readonly property real _gapTop: _page ? KitTheme.navBarHeight : (flickable ? flickable.topMargin - _hold : 0)

    property bool _armed: false
    property real _hold: 0
    property bool _ending: false

    width: flickable ? flickable.width : 0
    height: 0
    x: flickable ? flickable.x : 0
    y: flickable ? flickable.y : 0
    z: 1

    function _findPage(f) {
        let p = f ? f.parent : null
        while (p) {
            if (p._kitPage === true)
                return p
            p = p.parent
        }
        return null
    }

    // ---------------------------------------------------------------- hold
    KitSpring {
        id: holdSpring
        preset: KitMotion.smooth
        epsilon: 0.05
        onValueChanged: root._applyHold(value)
    }
    Component.onDestruction: holdSpring.stop()

    function _applyHold(h) {
        const f = flickable
        const prev = _hold
        if (!f || h === prev)
            return
        // Content resting at the top follows the hold; scrolled or dragged content stays put.
        const restPrev = f.originY - f.topMargin
        const pinned = !f.dragging && Math.abs(f.contentY - restPrev) < 1.5
        _hold = h
        if (_page)
            _page._refreshHold = h
        else
            f.topMargin = f.topMargin + (h - prev)
        if (pinned)
            f.contentY = f.originY - f.topMargin
    }
    function _holdTo(h) {
        if (!hold && h > 0)
            return
        holdSpring.snapTo(_hold)
        holdSpring.animateTo(h, 0)
    }

    onRefreshingChanged: {
        if (refreshing) {
            _ending = false
            endTimer.stop()
            if (flickable && !flickable.dragging && _s <= 1)
                _holdTo(KitTheme.refreshHoldHeight)
        } else {
            // Fade the spinner first, then let the content come back.
            _ending = true
            endTimer.restart()
        }
    }
    Timer {
        id: endTimer
        interval: KitMotion.reduced ? 0 : 200
        onTriggered: {
            root._ending = false
            if (root._hold > 0)
                root._holdTo(0)
        }
    }

    Connections {
        target: root.flickable
        function onDraggingChanged() {
            const f = root.flickable
            if (f.dragging) {
                root._armed = !root.refreshing
                holdSpring.stop()
                return
            }
            root._armed = false
            if (root.refreshing && root.hold && root.pull > 0) {
                // Released while refreshing: hold where the finger left it, then settle at the
                // hold height (no bounce to the top in between).
                f.cancelFlick()
                const d = root.pull
                holdSpring.stop()
                root._applyHold(root._hold + d)
                f.contentY = f.originY - f.topMargin
                root._holdTo(KitTheme.refreshHoldHeight)
            }
        }
    }
    onPullChanged: {
        if (_armed && flickable && flickable.dragging && !refreshing && pull >= threshold) {
            _armed = false
            KitHaptics.impact(KitHaptics.Light)
            refresh()
        }
    }

    // ---------------------------------------------------------------- spinner
    Item {
        id: indicator
        objectName: "refreshSpinner"
        readonly property real size: 28
        width: size
        height: size
        x: (root.width - width) / 2
        // Centred in the gap the pull opens (moves with the held gap while refreshing).
        // While held it rides in the middle of the hold gap, just above the content.
        readonly property real centre: root._gapTop + (root._hold > 0 ? root.pull - root._hold / 2 : root.pull / 2)
        y: centre - height / 2
        // Shown while pulled, refreshing or fading out, and below the top of the gap; fades in
        // over the first 24 pt of pull. Set from change handlers, not bound: changing the
        // spinner can tick the hold spring synchronously, which moves the content and re-entered
        // the bindings (binding loops on visible / opacity).
        visible: false
        opacity: 0
        function _update() {
            const on = (root.pull > 2 || root.refreshing || root._ending) && centre > root._gapTop - 4
            const o = root._ending ? 0 : (root.refreshing ? 1 : KitMotion.clamp(root.pull / 24, 0, 1))
            if (visible !== on)
                visible = on
            fade.enabled = root._ending     // only the end of a refresh fades
            if (opacity !== o)
                opacity = o
        }
        onCentreChanged: _update()
        Component.onCompleted: _update()
        Connections {
            target: root
            function onPullChanged() { indicator._update() }
            function onRefreshingChanged() { indicator._update() }
            function on_EndingChanged() { indicator._update() }
            function on_GapTopChanged() { indicator._update() }
        }
        scale: root._ending ? 0.6 : 1
        Behavior on opacity { id: fade; enabled: false; NumberAnimation { duration: 200 } }
        Behavior on scale { enabled: root._ending; NumberAnimation { duration: 200 } }

        Item {
            id: ticks
            anchors.fill: parent
            readonly property int shown: root.refreshing || root._ending ? 8 : Math.min(8, Math.ceil(root.progress * 8 - 0.001))
            Repeater {
                model: 8
                delegate: Rectangle {
                    required property int index
                    readonly property real angle: index * 45 - 90
                    x: ticks.width / 2 + Math.cos(angle * Math.PI / 180) * 9 - width / 2
                    y: ticks.height / 2 + Math.sin(angle * Math.PI / 180) * 9 - height / 2
                    width: 2.6
                    height: 7.5
                    radius: width / 2
                    rotation: angle + 90
                    color: root.color
                    visible: index < ticks.shown
                    // Spinning: a fading trail behind the leading tick.
                    opacity: root.refreshing || root._ending ? 1 - ((8 - index) % 8) * 0.1 : 1
                }
            }
            RotationAnimator on rotation {
                running: root.refreshing && indicator.visible
                from: 0
                to: 360
                duration: 800
                loops: Animation.Infinite
            }
        }
    }
}
