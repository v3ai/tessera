// PhoneSwipe - swipe actions for plain-list rows (spec 2.4). Local until the Kit's SwipeActions
// has the fixes listed in docs/core-requests/kit-phone.md (destruction-time TypeError, fringe at
// rest, full swipe). Wraps a row; dragging it left reveals trailing action buttons.
//   PhoneSwipe {
//       actions: [{ name: "delete", text: "Delete", color: KitTheme.red, destructive: true }]
//       list: view                        // optional: closes on scroll / when another row opens
//       onTriggered: (name) => ...
//       PlainRow { title: "Ada" }
//   }
// Release past half the buttons (or a flick toward open) rests open; dragging past 60 % of the
// row width expands the first action over the whole revealed area, and releasing there performs
// it (a destructive one slides the row out first). Drive it from tests with open() / close() /
// trigger(name).
import QtQuick
import Tessera.Kit

Item {
    id: root
    property var actions: []
    property color background: KitTheme.background
    property bool swipeEnabled: true
    property Item list: null                // a ListView with `property Item openSwipe`
    property bool isLast: false             // forwarded to the row
    property bool isFirst: false
    property real cornerRadius: 0
    default property alias content: holder.data
    readonly property real revealed: -spring.value
    readonly property bool opened: spring.target < 0 && !_gone
    readonly property real maxReveal: {
        let w = 0
        for (let i = 0; i < _widths.length; ++i)
            w += _widths[i]
        return w
    }
    readonly property bool expanded: _expanded
    signal triggered(string name)

    implicitWidth: parent ? parent.width : KitTheme.screenWidth
    implicitHeight: holder.childrenRect.height
    width: parent ? parent.width : implicitWidth
    height: implicitHeight
    clip: true

    property bool _expanded: false
    property bool _gone: false
    // Button widths: max(74, text + 2 x 15).
    readonly property var _widths: {
        const out = []
        for (let i = 0; i < actions.length; ++i) {
            metrics.text = actions[i].text
            out.push(Math.max(PhoneTokens.swipeButtonMin, Math.ceil(metrics.width) + 30))
        }
        return out
    }
    TextMetrics {
        id: metrics
        font: PhoneTokens.swipeFont
    }

    // Forward the section position to the wrapped row (separator).
    function _forward() {
        for (let i = 0; i < holder.children.length; ++i) {
            const c = holder.children[i]
            if (c.isLast !== undefined)
                c.isLast = root.isLast
            if (c.isFirst !== undefined)
                c.isFirst = root.isFirst
        }
    }
    onIsLastChanged: _forward()
    onIsFirstChanged: _forward()
    Component.onCompleted: _forward()

    KitSpring {
        id: spring
        preset: KitMotion.snappy
    }
    KitSpring {
        // 0 = buttons side by side, 1 = the first one covers the revealed area.
        id: expandSpring
        preset: KitMotion.snappy
        epsilon: 0.0005
    }

    function open() {
        if (list)
            list.openSwipe = root
        spring.animateTo(-maxReveal, 0)
    }
    function close() {
        _setExpanded(false)
        spring.animateTo(0, 0)
    }
    function trigger(name) {
        KitHaptics.impact(KitHaptics.Medium)
        close()
        triggered(name)
    }
    function _setExpanded(on) {
        if (on === _expanded)
            return
        _expanded = on
        expandSpring.animateTo(on ? 1 : 0)
    }
    function _perform() {
        const a = actions[0]
        if (a.destructive) {
            // The row slides out, then the action runs (the list closes the gap).
            _gone = true
            spring.preset = KitMotion.smooth
            spring.animateTo(-root.width * 1.05, 0)
            slideOut.restart()
        } else {
            trigger(a.name)
        }
    }
    Timer {
        id: slideOut
        interval: 220
        onTriggered: {
            root._gone = false
            root._setExpanded(false)
            KitHaptics.impact(KitHaptics.Medium)
            root.triggered(root.actions[0].name)
        }
    }

    Connections {
        target: root.list
        ignoreUnknownSignals: true
        function onMovementStarted() { if (root.revealed > 0.5) root.close() }
        function onOpenSwipeChanged() { if (root.list.openSwipe !== root && root.revealed > 0.5) root.close() }
    }

    // Action buttons sit behind the row, right aligned; not drawn at rest (no fringe).
    Item {
        id: buttons
        anchors.right: parent.right
        width: root.revealed
        height: parent.height
        visible: root.revealed > 0.5
        Repeater {
            model: root.actions
            delegate: Rectangle {
                id: btn
                required property int index
                required property var modelData
                objectName: "swipeAction_" + modelData.name
                // Each button takes its share of the revealed width; when expanded the first one
                // takes all of it.
                readonly property real share: root.maxReveal > 0 ? (root._widths[index] || 0) / root.maxReveal : 0
                readonly property real before: {
                    let s = 0
                    for (let i = 0; i < index; ++i)
                        s += root._widths[i] || 0
                    return root.maxReveal > 0 ? s / root.maxReveal : 0
                }
                readonly property real e: expandSpring.value
                x: index === 0 ? 0 : KitMotion.mix(before * buttons.width, buttons.width, e)
                width: index === 0 ? KitMotion.mix(share * buttons.width, buttons.width, e) : share * buttons.width
                height: buttons.height
                z: index === 0 ? 1 : 0
                color: modelData.color !== undefined ? modelData.color : KitTheme.gray
                clip: true
                KitText {
                    // Anchored to the button's inner edge so the label travels with the row.
                    anchors.verticalCenter: parent.verticalCenter
                    x: btn.index === 0 && btn.e > 0.5 ? 15 : (parent.width - width) / 2
                    text: btn.modelData.text
                    color: PhoneTokens.swipeInk
                    font: PhoneTokens.swipeFont
                    elide: Text.ElideNone
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (btn.modelData.destructive && btn.index === 0)
                            root._perform()
                        else
                            root.trigger(btn.modelData.name)
                    }
                }
            }
        }
    }
    Rectangle {
        // The row itself, slid left over the buttons.
        id: face
        width: root.width
        height: root.height
        x: spring.value
        color: root.background
        Item {
            id: holder
            width: parent.width
            height: childrenRect.height
        }
        DragHandler {
            id: drag
            target: null
            enabled: root.swipeEnabled && root.actions.length > 0
            xAxis.enabled: true
            yAxis.enabled: false
            dragThreshold: 10
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByAnything
            property real start
            onActiveChanged: {
                if (active) {
                    start = spring.value
                    if (root.list)
                        root.list.openSwipe = root
                    return
                }
                const v = centroid.velocity.x
                if (root._expanded) {
                    root._perform()
                    return
                }
                const off = -spring.value
                if (v < -300 || (off > root.maxReveal * 0.5 && v <= 300)) {
                    spring.animateTo(-root.maxReveal, v)
                } else {
                    spring.animateTo(0, v)
                }
            }
            onTranslationChanged: {
                if (!active)
                    return
                let x = drag.start + translation.x
                if (x > 0)
                    x = KitMotion.rubberBand(x, 80)
                if (x < -root.width)
                    x = -root.width - KitMotion.rubberBand(-x - root.width, root.width)
                spring.snapTo(x)
                const full = -x > root.width * 0.6
                if (full !== root._expanded) {
                    KitHaptics.impact(KitHaptics.Light)
                    root._setExpanded(full)
                }
            }
        }
    }
}
