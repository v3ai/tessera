// WidgetStack — several widgets in one tile; swipe vertically to flip between
// them. The pages follow the finger 1:1 (rubber-banded at both ends) and settle
// on a spring with the release velocity (at most one page per flick); a column of
// dots beside the tile shows the position while touching and for a second after.
//
//   WidgetStack { size: "medium"; widgetIds: ["weather", "calendar", "clock"] }
//
// A host that owns the touch input (the home screen) drives the paging with
// beginExternalDrag() / externalDragTo(dy) / endExternalDrag(velocityY).
import QtQuick
import QtQuick.Effects
import Tessera.Core

WidgetFrame {
    id: root
    size: "small"
    contentMargin: 0
    property var widgetIds: ["clock", "weather", "calendar", "battery"]
    property int currentIndex: 0
    // fractional page position while dragging / settling
    readonly property real position: pos.value
    readonly property int count: widgetIds.length
    readonly property bool dragging: drag.active || _external
    // True from the first vertical move until the release; the home screen binds
    // its own pull-down handler's `enabled` to !stack.gestureActive.
    readonly property bool gestureActive: dragging
    // Taps go to the widget on top (a stack itself has no action).
    signal pageTapped(string widgetId)
    onTapped: if (count > 0) pageTapped(widgetIds[Math.max(0, Math.min(count - 1, currentIndex))])

    // The page indicator sits 6 pt outside the trailing edge; a stack in the rightmost
    // column (no room outside) draws it inside the tile.
    property bool indicatorInside: false
    // Shown while touching/animating and for indicatorLinger ms after.
    readonly property bool indicatorShown: count > 1 && (dragging || pos.running || _lingerLeft > 0)
    readonly property int indicatorLinger: 1000
    property real _lingerLeft: 0
    readonly property bool _moving: dragging || pos.running
    // The linger is a plain animation, not a Timer: a QML Timer is a paused animation, and one
    // (re)started as the spring settles trips Qt's animation driver in tests
    // ("stopAnimationDriver: driver is not running").
    on_MovingChanged: {
        lingerAnim.stop()
        if (_moving) _lingerLeft = 1
        else lingerAnim.start()
    }
    NumberAnimation { id: lingerAnim; target: root; property: "_lingerLeft"; from: 1; to: 0; duration: root.indicatorLinger }

    // Smart rotation: when `smartRotate` is on, the stack moves to the most relevant
    // widget for the time of day. `suggestedIndex` can also be set from outside (an
    // event is about to start). A stack never rotates while someone looks at it: while
    // `visibleToUser` the suggestion waits for the next time it appears (unlock, app
    // close). At most once per `rotateInterval` ms, never within `manualHold` ms of the
    // person paging it.
    property bool smartRotate: false
    property int suggestedIndex: -1
    property bool visibleToUser: true
    property real rotateInterval: 15 * 60 * 1000
    property real manualHold: 10 * 60 * 1000
    property real _lastRotate: -1e15
    property real _lastManual: -1e15
    readonly property int _hour: Clock.now.getHours()
    function relevanceIndex(hour: var): var {
        // weather in the morning, calendar through the working day, battery late
        // at night, clock in the evening.
        var best = -1, bestScore = -1
        for (var i = 0; i < widgetIds.length; ++i) {
            var id = widgetIds[i], sc = 0
            if (id === "weather") sc = (hour >= 5 && hour < 10) ? 3 : 1
            else if (id === "calendar") sc = (hour >= 10 && hour < 18) ? 3 : 1.5
            else if (id === "battery") sc = (hour >= 22 || hour < 5) ? 3 : 0.5
            else if (id === "clock") sc = (hour >= 18 && hour < 22) ? 3 : 1
            if (sc > bestScore) { bestScore = sc; best = i }
        }
        return best
    }
    function _applySuggestion(animated: var): void {
        var i = suggestedIndex
        if (i < 0 || i >= count || i === currentIndex)
            return
        if (dragging || pressed)
            return
        var now = Date.now()
        if (now - _lastRotate < rotateInterval || now - _lastManual < manualHold)
            return
        _lastRotate = now
        // move the spring first: a start + stop in one call stack upsets Qt's animation driver
        if (animated && !ShellState.reduceMotion) pos.animateTo(i)
        else pos.snapTo(i)
        currentIndex = i
    }
    on_HourChanged: if (smartRotate) suggestedIndex = relevanceIndex(_hour)
    onSmartRotateChanged: if (smartRotate) suggestedIndex = relevanceIndex(_hour)
    // Hidden: change silently. Visible: wait until the stack appears again.
    onSuggestedIndexChanged: if (!visibleToUser) _applySuggestion(false)
    onVisibleToUserChanged: if (visibleToUser) _applySuggestion(true)

    function componentFor(id: var): var {
        switch (id) {
        case "clock": return clockC
        case "battery": return batteryC
        case "weather": return weatherC
        case "calendar": return calendarC
        default: return null
        }
    }
    Component { id: clockC; ClockWidget {} }
    Component { id: batteryC; BatteryWidget {} }
    Component { id: weatherC; WeatherWidget {} }
    Component { id: calendarC; CalendarWidget {} }

    function goTo(index: var): void {
        var i = Math.max(0, Math.min(count - 1, index))
        if (i !== currentIndex)
            Haptics.selection()
        pos.animateTo(i)
        currentIndex = i
    }
    function next(): void { goTo(currentIndex + 1) }
    function previous(): void { goTo(currentIndex - 1) }

    // Crisp settle without overshoot, like the home pager.
    readonly property var pageSpring: ({ response: 0.36, dampingFraction: 1.0 })
    SpringValue {
        id: pos
        preset: root.pageSpring
        epsilon: 0.001
    }
    onCurrentIndexChanged: if (!dragging && Math.abs(pos.target - currentIndex) > 0.001) pos.animateTo(currentIndex)

    // ---- paging (own DragHandler or a host's touch layer)
    property real _startPos: 0
    property bool _external: false
    function _begin(): void {
        _startPos = pos.value
        pos.stop()
    }
    // dy: finger translation in points since the drag began (down is positive).
    function _track(dy: var): void {
        var h = Math.max(1, root.height)
        var raw = _startPos - dy / h
        var lo = 0, hi = Math.max(0, count - 1)
        if (raw < lo) raw = lo - Motion.rubberBand((lo - raw) * h, h, 0.55) / h
        else if (raw > hi) raw = hi + Motion.rubberBand((raw - hi) * h, h, 0.55) / h
        pos.snapTo(raw)
    }
    // vy: finger velocity in points/s at lift (0 if it rested).
    function _end(vy: var): void {
        var vPages = -vy / Math.max(1, root.height)
        var projected = Motion.project(pos.value, vPages, 0.998)
        var target = Math.round(Math.max(0, Math.min(count - 1, projected)))
        // never more than one page per flick
        var base = Math.round(_startPos)
        target = Math.max(base - 1, Math.min(base + 1, target))
        target = Math.max(0, Math.min(count - 1, target))
        if (target !== currentIndex) {
            Haptics.selection()
            _lastManual = Date.now()
        }
        pos.animateTo(target, vPages)
        currentIndex = target
    }
    function beginExternalDrag(): void { _external = true; _begin() }
    function externalDragTo(dy: var): void { if (_external) _track(dy) }
    function endExternalDrag(vy: var): void { if (!_external) return; _external = false; _end(vy || 0) }

    Item {
        id: viewport
        anchors.fill: parent
        // Clipped to the tile's continuous-corner outline, not a square.
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: clipMask
        }

        Repeater {
            model: root.widgetIds
            Item {
                id: page
                required property string modelData
                required property int index
                readonly property real d: index - pos.value
                width: viewport.width
                height: viewport.height
                y: d * viewport.height
                visible: Math.abs(d) < 1.0
                // quadratic: a page coming in is mostly opaque early in the drag
                opacity: 1 - 0.75 * Math.pow(Math.min(1, Math.abs(d)), 2)
                scale: 1 - 0.05 * Math.min(1, Math.abs(d))
                layer.enabled: Math.abs(d) > 0.01 && Math.abs(d) < 1
                // Blur Quality: blurred at Theme.blurTexScale px per point once the blur is strong
                // enough to hide it (|d| > 0.45); the start of a scroll keeps the full resolution.
                layer.smooth: true
                layer.textureSize: Theme.blurEfficient && Math.abs(d) > 0.45 ? Theme.blurTexSize(width, height) : Qt.size(0, 0)
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 24
                    blur: Math.min(1, Math.abs(page.d)) * 0.55
                    autoPaddingEnabled: false
                }
                Loader {
                    id: loader
                    objectName: "stackPage_" + page.modelData
                    anchors.fill: parent
                    sourceComponent: root.componentFor(page.modelData)
                    active: Math.abs(page.d) < 1.5
                }
                Binding { target: loader.item; property: "size"; value: root.size; when: loader.item }
                Binding { target: loader.item; property: "framed"; value: false; when: loader.item }
                Binding { target: loader.item; property: "interactive"; value: false; when: loader.item }
                Binding { target: loader.item; property: "width"; value: viewport.width; when: loader.item }
                Binding { target: loader.item; property: "height"; value: viewport.height; when: loader.item }
            }
        }
    }

    Item {
        id: clipMask
        visible: false
        layer.enabled: true
        width: root.width
        height: root.height
        ContinuousRect {
            anchors.fill: parent
            radius: Theme.radius.widget
            fillColor: "black"
        }
    }

    // page indicator: 5 pt dots, 4 pt apart, 6 pt outside the trailing edge
    Column {
        id: indicator
        objectName: "stackDots"
        // shown / hidden at once: the stack never animates while nothing moves on screen
        visible: opacity > 0.01
        opacity: root.indicatorShown ? 1 : 0
        x: root.indicatorInside ? root.width - width - 6 : root.width + 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        Repeater {
            model: root.count
            Rectangle {
                required property int index
                width: 5; height: 5; radius: 2.5
                color: root.indicatorInside ? Theme.label : Theme.onWallpaper
                opacity: 0.3 + 0.7 * Math.max(0, 1 - Math.abs(index - pos.value))
            }
        }
    }

    // Vertical drag; horizontal drags fall through to the home pager.
    DragHandler {
        id: drag
        target: null
        xAxis.enabled: false
        yAxis.enabled: true
        // Take over from any other handler (the home pager's drag) and refuse to
        // be taken over once active, so a stack swipe never opens search.
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        property double lastMove: 0
        onActiveChanged: {
            if (active) {
                root._begin()
                return
            }
            // a finger that rested before lifting does not flick
            var vy = Date.now() - lastMove > 80 ? 0 : centroid.velocity.y
            root._end(vy)
        }
        onTranslationChanged: {
            if (!active)
                return
            lastMove = Date.now()
            root._track(translation.y)
        }
    }
}
