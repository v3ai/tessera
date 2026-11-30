// WidgetStack — several widgets in one tile; swipe vertically to flip between
// them. The pages follow the finger 1:1 (rubber-banded at both ends) and settle
// on a spring with the release velocity; a small dot column shows the position.
//
//   WidgetStack { size: "medium"; widgetIds: ["weather", "calendar", "clock"] }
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
    readonly property bool dragging: drag.active
    // True from the first vertical move until the release; the home screen binds
    // its own pull-down handler's `enabled` to !stack.gestureActive.
    readonly property bool gestureActive: drag.active
    // Taps go to the widget on top (a stack itself has no action).
    signal pageTapped(string widgetId)
    onTapped: if (count > 0) pageTapped(widgetIds[Math.max(0, Math.min(count - 1, currentIndex))])

    // Smart rotation: when `smartRotate` is on, the stack shows the most relevant
    // widget for the time of day while nobody is touching it. `suggestedIndex`
    // can also be set from outside (e.g. an event is about to start).
    property bool smartRotate: false
    property int suggestedIndex: -1
    readonly property int _hour: Clock.now.getHours()
    function relevanceIndex(hour) {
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
    property int _pending: -1
    function _applySuggestion(i) {
        if (i < 0 || i >= count || i === currentIndex)
            return
        if (drag.active || pressed) { _pending = i; return }
        goTo(i)
    }
    on_HourChanged: if (smartRotate) suggestedIndex = relevanceIndex(_hour)
    onSmartRotateChanged: if (smartRotate) suggestedIndex = relevanceIndex(_hour)
    onSuggestedIndexChanged: _applySuggestion(suggestedIndex)
    onPressedChanged: if (!pressed && !gestureActive && _pending >= 0) { var q = _pending; _pending = -1; _applySuggestion(q) }
    onGestureActiveChanged: if (!gestureActive && _pending >= 0 && !pressed) { var p = _pending; _pending = -1; _applySuggestion(p) }

    function componentFor(id) {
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

    function goTo(index) {
        var i = Math.max(0, Math.min(count - 1, index))
        if (i !== currentIndex)
            Haptics.selection()
        currentIndex = i
        pos.animateTo(i)
    }
    function next() { goTo(currentIndex + 1) }
    function previous() { goTo(currentIndex - 1) }

    SpringValue {
        id: pos
        preset: Motion.standard
        epsilon: 0.001
    }
    onCurrentIndexChanged: if (!drag.active && Math.abs(pos.target - currentIndex) > 0.001) pos.animateTo(currentIndex)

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

    // page dots
    Column {
        objectName: "stackDots"
        visible: root.count > 1
        anchors.right: parent.right
        anchors.rightMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Repeater {
            model: root.count
            Rectangle {
                required property int index
                width: 5; height: 5; radius: 2.5
                color: Theme.label
                opacity: 0.25 + 0.6 * Math.max(0, 1 - Math.abs(index - pos.value))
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
        property real startPos: 0
        onActiveChanged: {
            if (active) {
                startPos = pos.value
                pos.stop()
                return
            }
            // release: project where a flick would end and hand over the velocity
            var vPages = -centroid.velocity.y / Math.max(1, root.height)
            var projected = Motion.project(pos.value, vPages)
            var target = Math.round(Math.max(0, Math.min(root.count - 1, projected)))
            // never skip more than one page per flick
            target = Math.max(root.currentIndex - 1, Math.min(root.currentIndex + 1, target))
            if (target !== root.currentIndex)
                Haptics.selection()
            root.currentIndex = target
            pos.animateTo(target, vPages)
        }
        onTranslationChanged: {
            if (!active)
                return
            var raw = startPos - translation.y / Math.max(1, root.height)
            var over = 0
            if (raw < 0) over = raw
            else if (raw > root.count - 1) over = raw - (root.count - 1)
            var clamped = Math.max(0, Math.min(root.count - 1, raw))
            pos.snapTo(clamped + Motion.rubberBand(over, 1.0) * 0.35)
        }
    }
}
