// SwipeActions - wraps a row; dragging it left reveals the trailing actions, dragging it right
// the leading ones. A long ("full") swipe performs the edge-most action.
//   SwipeActions {
//       actions: [{ name: "delete", text: "Delete", style: "destructive" },     // actions[0]: at the edge
//                 { name: "flag", text: "Flag", color: KitTheme.orange }]
//       leadingActions: [{ name: "pin", text: "Pin", icon: "star", color: KitTheme.orange }]
//       onTriggered: (name) => ...
//       ListRow { title: "Meeting notes" }
//   }
// Action fields: name, text, icon, color, style ("normal" | "destructive": red, and a full swipe
// slides the row away and collapses it before `triggered`), confirm (row stays open; call close()
// after asking). `trailingActions` is the same list as `actions`. Only one row is open at a time;
// an open row closes when the list scrolls, on a tap elsewhere, when another row swipes, and a tap
// on the open row only closes it. Drive it from tests with open(side) / close() / trigger(name).
// Buttons are "swipeAction_<name>"; the button layers are "trailingActionLayer" /
// "leadingActionLayer" (not visible while the row is closed).
import QtQuick
import QtQuick.Window
import "SwipeRegistry.js" as Registry

Item {
    id: root
    property var actions: []
    property alias trailingActions: root.actions
    property var leadingActions: []
    property bool fullSwipe: true              // trailing: a long swipe performs actions[0]
    property bool leadingFullSwipe: true
    property real actionWidth: 74              // minimum natural width of a button
    property color background: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
    property bool isLast: false                // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    default property alias content: holder.data
    // Revealed width of the open side (>= 0).
    readonly property real revealed: Math.abs(spring.value)
    readonly property bool opened: spring.target !== 0
    readonly property string openSide: spring.target < 0 ? "trailing" : spring.target > 0 ? "leading" : ""
    readonly property real maxReveal: _sum(_trailWidths)
    readonly property real leadingMaxReveal: _sum(_leadWidths)
    readonly property bool expanded: _expanded
    // Dragged past this fraction of the row width (and past the buttons), releasing runs the
    // edge-most action (full swipe).
    property real fullSwipeFraction: 0.55
    readonly property bool fullSwipeArmed: _expanded
    signal triggered(string name)

    KitGesture.claimsHorizontal: actions.length > 0 || leadingActions.length > 0

    implicitWidth: parent ? parent.width : 320
    implicitHeight: holder.childrenRect.height
    width: parent ? parent.width : implicitWidth
    height: implicitHeight * collapseSpring.value
    // Clipped only while the face is off its rest position or the row collapses: a resting row
    // draws nothing outside itself, and an unclipped row batches with its neighbours on the GPU.
    clip: spring.value !== 0 || collapseSpring.value !== 1 || _removing

    // The buttons (and the text measurements behind their widths) are made the first time the
    // row is swiped or opened; most rows of a long list never are.
    property bool _armed: false

    // ---------------------------------------------------------------- geometry
    function _natural(a) {
        if (!a)
            return actionWidth
        const t = a.text !== undefined ? String(a.text) : ""
        return Math.max(actionWidth, t !== "" ? Math.ceil(KitTheme._actionMetrics.advanceWidth(t)) + 32 : 74)
    }
    readonly property var _trailWidths: _armed ? actions.map((a) => _natural(a)) : []
    readonly property var _leadWidths: _armed ? leadingActions.map((a) => _natural(a)) : []
    function _sum(a) {
        let s = 0
        for (let i = 0; i < a.length; ++i)
            s += a[i]
        return s
    }
    function _threshold(sideTotal) {
        return Math.max(sideTotal + 40, root.fullSwipeFraction * root.width)
    }
    function _isDestructive(a) {
        return a !== undefined && a !== null && a.style === "destructive"
    }
    function _colorOf(a) {
        if (a.color !== undefined)
            return a.color
        return _isDestructive(a) ? KitTheme.red : KitTheme.gray
    }

    // ---------------------------------------------------------------- springs
    KitSpring {
        id: spring
        preset: KitMotion.snappy
    }
    KitSpring {
        id: expandSpring
        response: 0.25
        dampingFraction: 0.85
        epsilon: 0.0005
    }
    KitSpring {
        id: collapseSpring
        preset: KitMotion.smooth
        epsilon: 0.0005
        value: 1
        onSettled: if (root._removing && value < 0.001) finishTimer.restart()
    }
    property bool _expanded: false
    property bool _removing: false
    property string _pending: ""

    Component.onDestruction: {
        spring.stop()
        expandSpring.stop()
        collapseSpring.stop()
        Registry.clear(root)
        _dropCatcher()
    }

    // Forward the section position to the wrapped row (separator, rounded corners).
    function _forward() {
        for (let i = 0; i < holder.children.length; ++i) {
            const c = holder.children[i]
            if (c.isLast !== undefined)
                c.isLast = root.isLast
            if (c.isFirst !== undefined)
                c.isFirst = root.isFirst
            if (c.cornerRadius !== undefined)
                c.cornerRadius = root.cornerRadius
        }
    }
    onIsLastChanged: _forward()
    onIsFirstChanged: _forward()
    onCornerRadiusChanged: _forward()

    // ---------------------------------------------------------------- API
    function open(side) {
        _armed = true
        const lead = side === "leading"
        const w = lead ? leadingMaxReveal : maxReveal
        if (w <= 0)
            return
        Registry.setOpen(root)
        spring.animateTo(lead ? w : -w, 0)
        _ensureCatcher()
    }
    function close() {
        _setExpanded(false, false)
        if (spring.target !== 0 || spring.value !== 0)
            spring.animateTo(0, 0)
        Registry.clear(root)
        _dropCatcher()
    }
    // A tap on a button (or a test) runs the action; no haptic of its own (motion spec 4.6).
    function trigger(name) {
        const a = _find(name)
        if (a && a.confirm === true) {
            triggered(name)
            return
        }
        close()
        triggered(name)
    }
    function _find(name) {
        const all = actions.concat(leadingActions)
        for (let i = 0; i < all.length; ++i)
            if (all[i].name === name)
                return all[i]
        return null
    }

    // Full swipe released past the threshold: perform the edge-most action of that side.
    function _perform(lead, velocity) {
        const a = lead ? leadingActions[0] : actions[0]
        if (!a)
            return
        if (a.confirm === true) {
            KitHaptics.impact(KitHaptics.Medium)
            spring.animateTo(lead ? leadingMaxReveal : -maxReveal, velocity)
            triggered(a.name)
            return
        }
        if (_isDestructive(a)) {
            // The row continues off screen, then collapses; the app removes the item in triggered.
            KitHaptics.impact(KitHaptics.Medium)
            _removing = true
            _pending = a.name
            Registry.clear(root)
            _dropCatcher()
            spring.animateTo(lead ? root.width : -root.width, velocity)
            collapseSpring.animateTo(0, 0)
            return
        }
        // No haptic on release: the threshold crossing already had its light impact.
        _setExpanded(false, false)
        spring.animateTo(0, velocity)
        Registry.clear(root)
        _dropCatcher()
        triggered(a.name)
    }
    function _finishRemove() {
        const name = _pending
        _pending = ""
        triggered(name)
        // Still here (the app kept the item): come back after a moment.
        restoreTimer.restart()
    }
    Timer {
        // Out of the spring's tick before the app removes the row.
        id: finishTimer
        interval: 0
        onTriggered: root._finishRemove()
    }
    Timer {
        id: restoreTimer
        interval: 350
        onTriggered: {
            root._removing = false
            root._setExpanded(false, false)
            spring.snapTo(0)
            collapseSpring.animateTo(1, 0)
        }
    }

    function _setExpanded(on, haptic) {
        if (_expanded === on)
            return
        _expanded = on
        expandSpring.animateTo(on ? 1 : 0, 0)
        if (haptic)
            KitHaptics.impact(KitHaptics.Light)
    }

    // ---------------------------------------------------------------- close on scroll / tap elsewhere
    property Item _flick: null
    function _findFlick() {
        let p = root.parent
        while (p) {
            if (p.flickableDirection !== undefined && p.contentY !== undefined) {
                _flick = p
                return
            }
            p = p.parent
        }
        _flick = null
    }
    Component.onCompleted: _findFlick()
    onParentChanged: _findFlick()
    Connections {
        target: root._flick
        ignoreUnknownSignals: true
        function onMovementStarted() { if (root.opened && !root._removing) root.close() }
    }

    property Item _catcher: null
    function _ensureCatcher() {
        if (_catcher)
            return
        const w = root.Window.window
        if (!w || !w.contentItem)
            return
        _catcher = catcherComp.createObject(w.contentItem)
    }
    function _dropCatcher() {
        if (_catcher) {
            _catcher.destroy()
            _catcher = null
        }
    }
    Component {
        id: catcherComp
        Item {
            // Never takes the touch: only notices presses outside the open row.
            anchors.fill: parent
            z: 1e6
            PointHandler {
                onActiveChanged: {
                    if (!active)
                        return
                    const p = point.scenePressPosition
                    const local = root.mapFromItem(null, p.x, p.y)
                    if (local.x < 0 || local.y < 0 || local.x > root.width || local.y > root.height)
                        root.close()
                }
            }
        }
    }

    // ---------------------------------------------------------------- action layers
    // Trailing buttons from the right edge inward (actions[0] at the edge), leading from the left.
    // Geometry is laid out in _layoutButtons() (every frame of the springs).
    Item {
        id: trailLayer
        objectName: "trailingActionLayer"
        width: root.width
        height: root.height
        // Not drawn at all while closed: no colour fringe on rounded card corners.
        visible: spring.value < -0.5 && root.actions.length > 0
        Repeater {
            id: trailButtons
            model: root._armed ? root.actions : []
            delegate: ActionButton { lead: false }
            onItemAdded: root._layoutButtons()
        }
    }
    Item {
        id: leadLayer
        objectName: "leadingActionLayer"
        width: root.width
        height: root.height
        visible: spring.value > 0.5 && root.leadingActions.length > 0
        Repeater {
            id: leadButtons
            model: root._armed ? root.leadingActions : []
            delegate: ActionButton { lead: true }
            onItemAdded: root._layoutButtons()
        }
    }
    component ActionButton: Rectangle {
        id: btn
        required property int index
        required property var modelData
        property bool lead: false
        property real e: 0                     // expansion of the edge-most button (0..1)
        objectName: "swipeAction_" + modelData.name
        z: index === 0 ? 2 : 1
        Accessible.role: Accessible.Button
        Accessible.name: modelData.text !== undefined ? modelData.text : modelData.name
        Column {
            // Centred; an expanding edge action keeps its label next to the row.
            readonly property real centred: (btn.width - width) / 2
            x: btn.lead ? KitMotion.mix(centred, btn.width - width - 16, btn.e)
                        : KitMotion.mix(centred, 16, btn.e)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            opacity: KitMotion.clamp(btn.width / 40, 0, 1)
            KitIcon {
                visible: btn.modelData.icon !== undefined && btn.modelData.icon !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                name: visible ? btn.modelData.icon : "info"
                size: 22
                color: KitTheme.labelOnAccent
            }
            KitText {
                visible: text !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                text: btn.modelData.text !== undefined ? btn.modelData.text : ""
                color: KitTheme.labelOnAccent
                font: KitTheme.styleFont(btn.modelData.icon !== undefined && btn.modelData.icon !== ""
                                         ? "footnote" : "subheadline", Font.Medium)
                elide: Text.ElideNone
            }
        }
        MouseArea {
            objectName: "swipeActionArea"
            anchors.fill: parent
            onClicked: btn.activated(btn.modelData.name)
        }
        signal activated(string name)
        Component.onCompleted: activated.connect(root._buttonClicked)
    }
    function _buttonClicked(name) {
        if (!_removing)
            trigger(name)
    }

    function _layoutSide(rep, acts, widths, lead) {
        const total = _sum(widths)
        const reveal = lead ? Math.max(0, spring.value) : Math.max(0, -spring.value)
        const e = expandSpring.value
        const f = total > 0 ? reveal / total : 0
        let offset = 0
        for (let i = 0; i < rep.count; ++i) {
            const b = rep.itemAt(i)
            if (!b)
                continue
            const nat = widths[i] !== undefined ? widths[i] : actionWidth
            const propW = nat * f                 // proportional unfold / share of the extra width
            const w = i === 0 ? propW + (reveal - propW) * e : propW
            const off = i === 0 ? 0 : offset * (1 - e)
            b.width = w
            b.height = root.height
            b.x = lead ? off : root.width - off - w
            b.e = i === 0 ? e : 0
            b.color = _colorOf(acts[i])
            const r = i === 0 ? root.cornerRadius : 0
            b.topRightRadius = !lead && root.isFirst ? r : 0
            b.bottomRightRadius = !lead && root.isLast ? r : 0
            b.topLeftRadius = lead && root.isFirst ? r : 0
            b.bottomLeftRadius = lead && root.isLast ? r : 0
            offset += propW
        }
    }
    function _layoutButtons() {
        _layoutSide(trailButtons, actions, _trailWidths, false)
        _layoutSide(leadButtons, leadingActions, _leadWidths, true)
    }
    Connections {
        target: spring
        function onValueChanged() { root._layoutButtons() }
    }
    Connections {
        target: expandSpring
        function onValueChanged() { root._layoutButtons() }
    }
    onHeightChanged: _layoutButtons()
    onWidthChanged: _layoutButtons()
    on_TrailWidthsChanged: _layoutButtons()
    on_LeadWidthsChanged: _layoutButtons()


    Rectangle {
        // The row itself, slid over the buttons.
        id: face
        objectName: "swipeFace"
        width: root.width
        height: root.implicitHeight
        x: spring.value
        topLeftRadius: root.isFirst ? root.cornerRadius : 0
        topRightRadius: root.isFirst ? root.cornerRadius : 0
        bottomLeftRadius: root.isLast ? root.cornerRadius : 0
        bottomRightRadius: root.isLast ? root.cornerRadius : 0
        color: root.background
        Item {
            id: holder
            width: root.width
            height: childrenRect.height
        }
        MouseArea {
            // While open, a tap on the row only closes it (the row is not activated).
            anchors.fill: parent
            z: 10
            enabled: root.opened && !root._removing
            onClicked: root.close()
        }
    }

    // ---------------------------------------------------------------- gesture
    property bool _decided: false
    property bool _blocked: false
    property real _start: 0
    DragHandler {
        id: drag
        target: null
        xAxis.enabled: true
        yAxis.enabled: false
        enabled: !root._removing      // also with no actions yet: apps may add them once the row moves
        dragThreshold: root._blocked ? 30000 : KitTheme.touchSlop + 2
        // Once ours, the list cannot take the touch until release.
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        onGrabChanged: (transition, point) => {
            if (transition !== PointerDevice.GrabPassive || active)
                return
            root._decided = false
            // A list already scrolling keeps the touch.
            root._blocked = root._flick !== null && root._flick.moving === true
            root._decided = root._blocked
        }
        onCentroidChanged: {
            if (active || root._decided || centroid.pressedButtons === Qt.NoButton)
                return
            const dx = centroid.position.x - centroid.pressPosition.x
            const dy = centroid.position.y - centroid.pressPosition.y
            if (Math.abs(dx) < KitTheme.touchSlop && Math.abs(dy) < KitTheme.touchSlop)
                return
            root._decided = true
            // Within 30 degrees of horizontal, otherwise the touch is the list's.
            if (Math.abs(dx) < 1.73 * Math.abs(dy))
                root._blocked = true
        }
        onActiveChanged: {
            if (active) {
                root._armed = true
                Registry.setOpen(root)
                restoreTimer.stop()
                root._start = spring.value
                spring.snapTo(spring.value)
                return
            }
            // Release velocity tracked by the spring from the finger samples (0 after a rest).
            root._release(spring.releaseVelocity())
        }
        onTranslationChanged: {
            if (!active)
                return
            root._track(root._start + translation.x)
        }
    }

    function _track(x) {
        const lead = x > 0
        const acts = lead ? leadingActions : actions
        const total = lead ? leadingMaxReveal : maxReveal
        const full = lead ? leadingFullSwipe : fullSwipe
        let r = Math.abs(x)
        if (acts.length === 0)
            r = KitMotion.rubberBand(r, 80) * 0.5          // nothing on this side: a little give
        else if (r > total && !full)
            r = total + KitMotion.rubberBand(r - total, total)
        r = Math.min(r, root.width)
        spring.snapTo(lead ? r : -r)
        if (acts.length > 0 && full)
            _setExpanded(r >= _threshold(total), true)
        else
            _setExpanded(false, false)
    }

    function _release(v) {
        const x = spring.value
        const lead = x > 0
        const acts = lead ? leadingActions : actions
        const total = lead ? leadingMaxReveal : maxReveal
        const r = Math.abs(x)
        if (_expanded && acts.length > 0) {
            _perform(lead, v)
            return
        }
        // v toward closing: positive for the trailing side, negative for the leading side.
        const closingSpeed = lead ? -v : v
        if (acts.length > 0 && r + 0.2 * Math.abs(v) >= 0.5 * total && closingSpeed <= 300) {
            Registry.setOpen(root)
            spring.animateTo(lead ? total : -total, v)
            _ensureCatcher()
        } else {
            spring.animateTo(0, v)
            Registry.clear(root)
            _dropCatcher()
        }
    }
}
