// NotificationBanners - incoming notifications drop in from the top on a
// material card.
//
//  * the card follows the finger 1:1; swipe up (or fling) dismisses it,
//  * pull down (24 pt or a flick) to open the long look: the full text and the
//    action menu on a blurred backdrop,
//  * tap opens the app behind the notification,
//  * it leaves by itself after `dwell` ms (not while touched; critical ones stay 3x
//    longer, an opened one 2x; apps set to persistent banners stay until handled),
//  * a newer banner of the same app/thread updates this one in place (a small
//    bump); one of another group pushes the old one out and drops in 80 ms later,
//  * closing the long look (tap outside, close button, swipe up, an action) takes
//    the banner with it.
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
    readonly property bool active: card.visible || longLook.isOpen
    readonly property var current: _current
    readonly property bool expanded: _expanded
    readonly property Item longLookItem: longLook

    property var _current: null
    property bool _expanded: false
    property var _queue: []
    property bool _leaving: false

    readonly property real restY: Theme.safeArea.top + Theme.spacing.xs
    readonly property real hiddenY: -(card.height + Theme.spacing.xl)
    // Springs of 10.3: entry with a slight overshoot, exit without.
    readonly property var bannerIn: ShellState.reduceMotion ? ({ response: 0.42, dampingFraction: 1.0 })
                                                            : ({ response: 0.42, dampingFraction: 0.78 })
    readonly property var bannerOut: ({ response: 0.30, dampingFraction: 1.0 })
    // Delay of the next banner's entry after the old one started to leave.
    readonly property int replaceOverlap: 80
    // Settings > Notifications > <app> > Banner style: "temporary" (default) | "persistent".
    function isPersistent(d: var): var {
        if (!d || !d.appId)
            return false
        return SettingsStore.valueAt(["notifications", "apps", d.appId, "bannerStyle"], "temporary") === "persistent"
    }
    readonly property bool persistent: _current !== null && isPersistent(_current)

    readonly property bool _canShow: !ShellState.locked && !ShellState.ncOpen && !ShellState.ccOpen && ShellState.ncProgress === 0

    function _show(id: var): void {
        var d = NotificationStore.get(id)
        if (!d.id)
            return
        if (d.appId.length > 0 && d.appId === ShellState.foregroundAppId)
            return
        if (_current && _current.id === id) {
            // The sender replaced the text: update in place, keep the card where it is.
            _current = d
            _restartHold()
            return
        }
        // The phone buzzes when something arrives, also when it is locked or the center is
        // open and the visual banner is left to the lists.
        if (!d.silent)
            Haptics.notification(d.urgency >= 2 ? Haptics.Warning : Haptics.Success)
        if (!_canShow)
            return
        if (_current && !_leaving && !_expanded && !drag.active && !finger.active && d.group === _current.group && d.group) {
            // Same app / thread: the banner shows the newer one in place with a small bump (10.3).
            NotificationStore.markSeen(_current.id)
            _current = d
            if (!ShellState.reduceMotion) {
                bump.snapTo(0.02)
                bump.animateTo(0)
            }
            _restartHold()
            return
        }
        if (_current) {
            // Newer banner of another group: queue it and let the old card leave unless a finger
            // is on it; the new one drops in `replaceOverlap` ms later while the old one is still going.
            _queue = _queue.concat([d])
            if (!drag.active && !finger.active)
                _replace()
            return
        }
        _present(d)
    }

    // The current card hands over to a ghost copy that leaves on its own spring, so the next
    // banner can start its entry before the old one is gone.
    function _replace(): void {
        if (!_current || _leaving)
            return
        if (_expanded) {
            _expanded = false   // the long look closes on its own; its dismissal is not ours any more
            longLook.hide()
        } else {
            ghost.notification = _current
            ghost.expansion = grow.value
            ghostSlide.snapTo(slide.value)
            ghostSlide.animateTo(hiddenY - Theme.spacing.xl)
        }
        NotificationStore.markSeen(_current.id)
        _current = null
        _expanded = false
        grow.snapTo(0)
        slide.snapTo(hiddenY)
        hold.stop()
        overlap.restart()
    }
    Timer { id: overlap; interval: root.replaceOverlap; onTriggered: root._next() }

    function _restartHold(): void {
        if (persistent)
            hold.stop()
        else
            hold.restart()
    }

    function _present(d: var): void {
        _current = d
        _expanded = false
        _leaving = false
        grow.snapTo(0)
        bump.snapTo(0)
        slide.snapTo(hiddenY)
        slide.preset = bannerIn
        slide.animateTo(restY)
        _restartHold()
    }

    function _leave(velocity: var): void {
        if (!_current || _leaving)
            return
        _leaving = true
        hold.stop()
        if (_expanded) {
            // The long look takes the banner with it (off the top); _next() runs when it is gone.
            longLook.hide()
            return
        }
        slide.preset = bannerOut
        slide.animateTo(hiddenY, velocity)
        // Already out of sight (a banner replaced before it finished dropping in): no spring to wait for.
        if (!slide.running)
            _next()
    }

    function _next(): void {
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

    function _dropAll(): void {
        _queue = []
        _leave(0)
    }

    function _open(): void {
        if (!_current)
            return
        var d = _current
        NotificationActions.open(d, content.iconItem)
        _leave(0)
    }

    // Pulled down far enough: the long look opens out of the banner's frame.
    function _openLongLook(): void {
        if (!_current || _expanded || _leaving)
            return
        _expanded = true
        longLook.show(_current, card)
        grow.snapTo(0)
        Haptics.impact(Haptics.Medium)
        _restartHold()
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
        function onCcOpenChanged() { if (ShellState.ccOpen) root._dropAll() }
        function onCcProgressChanged() { if (ShellState.ccProgress > 0.02) root._dropAll() }
        // The center is being pulled down over the banner.
        function onNcProgressChanged() { if (ShellState.ncProgress > 0.02) root._dropAll() }
    }

    Timer {
        id: hold
        // Longer for banners that matter or that the user opened, but never forever.
        interval: root.dwell * (root._current && root._current.urgency >= 2 ? 3 : root._expanded ? 2 : 1)
        running: false
        onTriggered: {
            if (root.persistent)
                return
            if (drag.active || tap.pressed)
                restart()
            else
                root._leave(0)
        }
    }

    SpringValue {
        id: slide
        objectName: "bannerSlide"   // tests wait for it to stop
        preset: Motion.snappy
        // Only the leave spring runs while _leaving (the card may change height meanwhile, e.g. the preview
        // hides on lock, so do not compare with hiddenY).
        onSettled: if (root._leaving) root._next()
    }
    SpringValue { id: grow; preset: Motion.snappy }
    // In-place update bump (1.0 -> 1.02 -> 1.0).
    SpringValue { id: bump; preset: Motion.snappy }
    SpringValue { id: ghostSlide; preset: root.bannerOut }

    // One blur of the underlay for the banner and its outgoing ghost: a banner that slides,
    // scales and grows then samples it instead of re-capturing and re-blurring (~7 passes)
    // on every frame it moves.
    MaterialBackdrop {
        id: bannerBackdrop
        active: card.visible || ghostCard.visible
    }

    // The previous banner on its way out while the next one drops in.
    Item {
        id: ghostCard
        objectName: "bannerGhost"
        x: card.x
        y: ghostSlide.value
        width: card.width
        height: ghost.height
        visible: ghostSlide.running && y > -height
        NotificationCard {
            id: ghost
            width: parent.width
            enabled: false
            sharedBackdrop: bannerBackdrop
        }
    }

    // The long look of the pulled banner (8): closing it ends the banner.
    NotificationLongLook {
        id: longLook
        anchors.fill: parent
        z: 1
        closeOffTop: true
        onActionTriggered: (id, key) => NotificationStore.invokeAction(id, key)
        onBodyTapped: (n, iconItem) => NotificationActions.open(n, iconItem)
        onDismissed: {
            if (!root._expanded)
                return
            root._expanded = false
            root._leaving = true
            slide.snapTo(root.hiddenY)
            root._next()
        }
    }

    Item {
        id: card
        objectName: "banner"
        x: NotificationActions.platterInset
        y: slide.value
        width: root.width - 2 * NotificationActions.platterInset
        height: content.height
        visible: root._current !== null && y > -height && !root._expanded
        // Entry: scale 0.96 -> 1 and fade in over the first 30 % of the drop; bump on in-place updates.
        readonly property real entry: Motion.clamp((slide.value - root.hiddenY) / Math.max(1, root.restY - root.hiddenY) / 0.3, 0, 1)
        scale: (ShellState.reduceMotion ? 1 : 0.96 + 0.04 * entry) + bump.value
        opacity: root._leaving || drag.active ? 1 : entry

        NotificationCard {
            id: content
            width: card.width
            notification: root._current || ({})
            expansion: grow.value
            showActions: false   // they are in the long look's menu
            sharedBackdrop: bannerBackdrop
        }

        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            id: tap
            onTapped: root._open()
        }
        // A finger resting on the banner (a newer one of the same app must not swap it under the finger).
        PointHandler { id: finger }

        DragHandler {
            id: drag
            target: null
            xAxis.enabled: false
            // Once the finger started on the banner the drag is ours: nothing below (home pager,
            // Search pull, app content, any other handler type) may take it over.
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real startY: 0
            property real lastMove: 0
            property real pulled: 0   // raw finger travel downwards (translation resets on release)
            onActiveChanged: {
                if (active) {
                    startY = slide.value
                    pulled = 0
                    hold.stop()
                    return
                }
                if (root._leaving) // a click that already dismissed it
                    return
                // The finger velocity goes to the spring (zero if it rested before lifting).
                var v = Date.now() - lastMove > 80 ? 0 : slide.velocity
                var up = slide.value - root.restY
                if (Motion.project(up, v, 0.998) < -card.height * 0.5 || up < -card.height * 0.45 || v < -500) {
                    root._leave(v)
                    return
                }
                if (!root._expanded && (pulled > 24 || v > 400)) {
                    slide.snapTo(root.restY)
                    root._openLongLook()
                    return
                }
                grow.animateTo(0)
                slide.animateTo(root.restY, v)
                root._restartHold()
            }
            onTranslationChanged: {
                if (!active)
                    return
                lastMove = Date.now()
                pulled = translation.y
                var y = startY + translation.y
                var rest = root.restY
                if (y > rest) {
                    // Pulling down: resistance, and more of the text shows along with it.
                    var pull = Motion.rubberBand(y - rest, 120, 0.55)
                    slide.snapTo(rest + pull)
                    grow.snapTo(Motion.clamp(pull / 40, 0, 1))
                } else {
                    slide.snapTo(y)
                }
            }
        }
    }
}
