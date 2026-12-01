// NotificationBanners - incoming notifications drop in from the top on a
// material card.
//
//  * the card follows the finger 1:1; swipe up (or fling) dismisses it,
//  * pull down to open the full text and the action buttons,
//  * tap opens the app behind the notification,
//  * it leaves by itself after `dwell` ms (not while touched; critical ones stay 3x
//    longer, an opened one 2x), and a newer banner pushes the old one out,
//  * an opened banner sits on a dimmed backdrop: tap outside to dismiss it.
//
// Banners are not shown while locked (the lock screen lists them), for the app
// that is already in the foreground, or while the Notification Center is open;
// the arrival haptic still plays in those cases (unless the sender asked for
// silence). Do Not Disturb is applied by NotificationStore (critical urgency passes).
import QtQuick
import Tessera.Core

Item {
    id: root

    // How long a banner stays, ms.
    property int dwell: 5000
    readonly property bool active: card.visible
    readonly property var current: _current
    readonly property bool expanded: _expanded

    property var _current: null
    property bool _expanded: false
    property var _queue: []
    property bool _leaving: false

    readonly property real restY: Theme.safeArea.top + Theme.spacing.xs
    readonly property real hiddenY: -(card.height + Theme.spacing.xl)

    readonly property bool _canShow: !ShellState.locked && !ShellState.ncOpen && ShellState.ncProgress === 0

    function _show(id) {
        var d = NotificationStore.get(id)
        if (!d.id)
            return
        if (d.appId.length > 0 && d.appId === ShellState.foregroundAppId)
            return
        if (_current && _current.id === id) {
            // The sender replaced the text: update in place, keep the card where it is.
            _current = d
            hold.restart()
            return
        }
        // The phone buzzes when something arrives, also when it is locked or the center is
        // open and the visual banner is left to the lists.
        if (!d.silent)
            Haptics.notification(d.urgency >= 2 ? Haptics.Warning : Haptics.Success)
        if (!_canShow)
            return
        if (_current) {
            // Newer banner: queue it and let the old card leave unless a finger is on it.
            _queue = _queue.concat([d])
            if (!drag.active)
                _leave(0)
            return
        }
        _present(d)
    }

    function _present(d) {
        _current = d
        _expanded = false
        _leaving = false
        grow.snapTo(0)
        slide.snapTo(hiddenY)
        slide.animateTo(restY)
        hold.restart()
    }

    function _leave(velocity) {
        if (!_current || _leaving)
            return
        _leaving = true
        if (_expanded) {
            _expanded = false
            grow.animateTo(0)
        }
        hold.stop()
        slide.animateTo(hiddenY, velocity)
        // Already out of sight (a banner replaced before it finished dropping in): no spring to wait for.
        if (!slide.running)
            _next()
    }

    function _next() {
        if (_current)
            NotificationStore.markSeen(_current.id)   // it has been shown: history from now on
        _current = null
        _expanded = false
        _leaving = false
        if (!_canShow)
            _queue = [] // those are in the lists already
        while (_queue.length > 0) {
            var d = _queue[0]
            _queue = _queue.slice(1)
            var fresh = NotificationStore.get(d.id)   // may have been closed meanwhile
            if (fresh.id) {
                _present(fresh)
                return
            }
        }
    }

    function _dropAll() {
        _queue = []
        _leave(0)
    }

    function _open() {
        if (!_current)
            return
        var d = _current
        NotificationActions.open(d, content.iconItem)
        _leave(0)
    }

    function _setExpanded(on) {
        if (on === _expanded)
            return
        _expanded = on
        grow.animateTo(on ? 1 : 0)
        if (on)
            Haptics.impact(Haptics.Medium)   // the long look opens
        hold.restart()
    }

    Connections {
        target: NotificationStore
        function onBanner(id) { root._show(id) }
        function onUpdated(id) {
            if (root._current && root._current.id === id)
                root._current = NotificationStore.get(id)
        }
        function onClosed(id) {
            // Gone from the list (clear, app closed it): take the banner away too.
            if (root._current && root._current.id === id && !root._leaving)
                root._leave(0)
        }
    }
    Connections {
        target: ShellState
        function onLockedChanged() { if (ShellState.locked) root._dropAll() }
        function onNcOpenChanged() { if (ShellState.ncOpen) root._dropAll() }
        // The center is being pulled down over the banner.
        function onNcProgressChanged() { if (ShellState.ncProgress > 0.02) root._dropAll() }
    }

    Timer {
        id: hold
        // Longer for banners that matter or that the user opened, but never forever.
        interval: root.dwell * (root._current && root._current.urgency >= 2 ? 3 : root._expanded ? 2 : 1)
        running: false
        onTriggered: {
            if (drag.active || tap.pressed)
                restart()
            else
                root._leave(0)
        }
    }

    SpringValue {
        id: slide
        preset: Motion.snappy
        // Only the leave spring runs while _leaving (the card may change height meanwhile, e.g. the preview
        // hides on lock, so do not compare with hiddenY).
        onSettled: if (root._leaving) root._next()
    }
    SpringValue { id: grow; preset: Motion.snappy }

    // Backdrop while a banner is opened: tap outside the card to send it away.
    Rectangle {
        id: scrim
        objectName: "bannerScrim"
        anchors.fill: parent
        color: Theme.dimmer
        opacity: grow.value
        visible: root._current !== null && (root._expanded || grow.value > 0.01)
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            enabled: root._expanded
            onTapped: {
                root._setExpanded(false)
                root._leave(0)
            }
        }
    }

    Item {
        id: card
        objectName: "banner"
        x: Theme.spacing.m
        y: slide.value
        width: root.width - 2 * Theme.spacing.m
        height: content.height
        visible: root._current !== null && y > -height

        NotificationCard {
            id: content
            width: card.width
            notification: root._current || ({})
            expansion: grow.value
            collapsedLines: 2
            onActionTriggered: (key) => {
                NotificationStore.invokeAction(root._current.id, key)
                root._leave(0)
            }
        }

        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            id: tap
            onTapped: root._open()
        }

        DragHandler {
            id: drag
            target: null
            xAxis.enabled: false
            // Once the finger started on the banner the drag is ours: nothing below (home pager,
            // Search pull, app content, any other handler type) may take it over.
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real startY: 0
            property real lastMove: 0
            onActiveChanged: {
                if (active) {
                    startY = slide.value
                    hold.stop()
                    return
                }
                if (root._leaving) // a click that already dismissed it
                    return
                // The finger velocity goes to the spring (zero if it rested before lifting).
                var v = Date.now() - lastMove > 80 ? 0 : slide.velocity
                var up = slide.value - root.restY
                if (Motion.project(up, v) < -card.height * 0.5 || up < -card.height * 0.45 || v < -500) {
                    root._leave(v)
                    return
                }
                if (content.expandable && !root._expanded) {
                    if (up > 12 || v > 300)
                        root._setExpanded(true)
                    else
                        grow.animateTo(0)
                }
                slide.animateTo(root.restY, v)
                hold.restart() // an opened banner leaves later too
            }
            onTranslationChanged: {
                if (!active)
                    return
                lastMove = Date.now()
                var y = startY + translation.y
                var rest = root.restY
                if (y > rest) {
                    // Pulling down: resistance, and the card opens along with it.
                    var pull = Motion.rubberBand(y - rest, 120)
                    slide.snapTo(rest + pull)
                    if (content.expandable && !root._expanded)
                        grow.snapTo(Motion.clamp(pull / 40, 0, 1))
                } else {
                    slide.snapTo(y)
                }
            }
        }
    }
}
