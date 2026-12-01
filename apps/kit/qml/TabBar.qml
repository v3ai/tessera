// TabBar - bottom tab bar (icon + label, optional badge).
//   TabBar { anchors.bottom: parent.bottom; width: parent.width
//            model: [{ title: "Home", icon: "home" }, { title: "Inbox", icon: "mail", badge: 3 }]
//            onSelected: (i) => stack.currentIndex = i }
// Model entries: title, icon (Kit glyph name) or iconPath (24x24 SVG path data), badge (count,
// or -1 for a dot), tint (selected colour, default KitTheme.accent).
// Two looks:
//   floating: false (default)  classic strip at the bottom edge, extends under the home indicator
//                              (height = tabBarHeight + safeBottom)
//   floating: true             capsule floating floatingInset above the bottom and from the
//                              sides, with a selection platter (TabView uses this)
// A tap selects on release (no haptic). Press and drag along the bar moves the selection
// (platter follows the finger, a selection tick per item crossed, release selects); dragging
// more than 40 pt out of the bar vertically cancels. `selected(i)` is emitted for every tap,
// also on the current item (reselect). Tab items are named "tab<i>", the platter
// "selectionPlate", the capsule "tabCapsule".
import QtQuick

Item {
    id: root
    property var model: []
    property int currentIndex: 0
    property bool floating: false
    // While dragging: the item under the finger (else currentIndex). Items draw it as selected.
    readonly property int highlightedIndex: touch.dragging && !touch.cancelled ? touch.hover : currentIndex
    readonly property bool dragging: touch.dragging
    signal selected(int index)

    readonly property int count: Array.isArray(model) ? model.length : (model ? model.length || 0 : 0)
    // Item strip geometry (inside the capsule for the floating look).
    readonly property real _inset: floating ? KitTheme.tabPlatterInset : 0
    readonly property real _stripWidth: (floating ? width - 2 * KitTheme.floatingInset : width) - 2 * _inset
    readonly property real _itemWidth: _stripWidth / Math.max(1, count)
    readonly property real _barHeight: floating ? KitTheme.tabCapsuleHeight : KitTheme.tabBarHeight

    implicitWidth: 393
    implicitHeight: floating ? KitTheme.tabCapsuleHeight + KitTheme.floatingInset
                             : KitTheme.tabBarHeight + KitTheme.safeBottom
    height: implicitHeight

    function _entry(i) { return i >= 0 && i < count ? model[i] : null }
    function _indexAt(x) {
        return Math.max(0, Math.min(count - 1, Math.floor(x / Math.max(1, _itemWidth))))
    }
    function _select(i, velocity) {
        platter.animateTo(i * _itemWidth, velocity)
        if (i !== currentIndex)
            currentIndex = i
        selected(i)
    }

    // Platter position (x of the selection platter inside the strip).
    KitSpring {
        id: platter
        response: 0.35
        dampingFraction: 0.8
        epsilon: 0.25
    }
    onCurrentIndexChanged: if (!touch.dragging) platter.animateTo(currentIndex * _itemWidth)
    on_ItemWidthChanged: if (!touch.dragging) platter.snapTo(currentIndex * _itemWidth)
    Component.onCompleted: platter.snapTo(currentIndex * _itemWidth)

    // ---- classic strip background
    Rectangle {
        visible: !root.floating
        anchors.fill: parent
        color: KitTheme.chromeFill
    }
    Rectangle {
        visible: !root.floating
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }

    // ---- floating capsule
    KitSurface {
        id: capsule
        objectName: "tabCapsule"
        visible: root.floating
        fill: KitTheme.barFill
        x: KitTheme.floatingInset
        width: root.width - 2 * KitTheme.floatingInset
        height: KitTheme.tabCapsuleHeight
    }

    Item {
        id: strip
        x: (root.floating ? KitTheme.floatingInset : 0) + root._inset
        y: root._inset
        width: root._stripWidth
        height: root._barHeight - 2 * root._inset

        Rectangle {
            id: plate
            objectName: "selectionPlate"
            visible: root.floating && root.count > 0
            x: Math.max(0, Math.min(strip.width - width, platter.value))
            width: root._itemWidth
            height: parent.height
            radius: height / 2
            color: KitTheme.surfacePlatter
            scale: touch.dragging && !touch.cancelled ? 1.08 : 1
            Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.002 } }
        }

        Repeater {
            model: root.model
            delegate: Item {
                id: tab
                required property int index
                required property var modelData
                objectName: "tab" + index
                readonly property bool current: root.highlightedIndex === index
                readonly property color tint: modelData.tint !== undefined ? modelData.tint : KitTheme.accent
                readonly property color tone: current ? tint : (root.floating ? KitTheme.label : KitTheme.gray)
                x: index * root._itemWidth
                width: root._itemWidth
                height: strip.height

                KitIcon {
                    id: glyph
                    x: (parent.width - width) / 2
                    // Floating: icon centre 21 pt below the capsule top; strip: column layout.
                    y: root.floating ? 21 - root._inset - height / 2 : (parent.height - height - 2 - label.implicitHeight) / 2
                    name: tab.modelData.icon !== undefined ? tab.modelData.icon : "info"
                    path: tab.modelData.iconPath !== undefined ? tab.modelData.iconPath : ""
                    size: 24
                    color: tab.tone
                    filled: false
                    scale: tab.current ? 1.0 : 0.94
                    Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                    Badge {
                        x: parent.width - 6
                        y: -6
                        count: tab.modelData.badge !== undefined && tab.modelData.badge > 0 ? tab.modelData.badge : 0
                        dot: tab.modelData.badge !== undefined && tab.modelData.badge < 0
                    }
                }
                KitText {
                    id: label
                    x: Math.max(2, (parent.width - width) / 2)
                    width: Math.min(implicitWidth, parent.width - 4)
                    y: root.floating ? KitTheme.tabCapsuleHeight - 13 - root._inset - baselineOffset
                                     : glyph.y + glyph.height + 2
                    text: tab.modelData.title !== undefined ? tab.modelData.title : ""
                    elide: Text.ElideRight
                    // Fixed size (an enlarged-item viewer serves large text); follows Bold Text.
                    font: root.floating ? KitTheme.fixed.tabBarLabelFloating : KitTheme.fixed.tabBarLabel
                    color: tab.tone
                }
            }
        }
    }

    MouseArea {
        id: touch
        objectName: "tabTouch"
        x: strip.x - root._inset
        width: root._stripWidth + 2 * root._inset
        height: root._barHeight
        property real pressX: 0
        property real pressY: 0
        property bool dragging: false
        property bool cancelled: false
        property int hover: -1
        property real lastX: 0
        property real lastT: 0
        property real vx: 0

        function stripX(mx) { return mx - root._inset }
        function reset() {
            dragging = false
            cancelled = false
            preventStealing = false
        }

        onPressed: (m) => {
            pressX = m.x
            pressY = m.y
            lastX = m.x
            lastT = Date.now()
            vx = 0
            cancelled = false
            hover = root._indexAt(stripX(m.x))
        }
        onPositionChanged: (m) => {
            const now = Date.now()
            const dt = Math.max(1, now - lastT)
            vx = 0.6 * vx + 0.4 * (m.x - lastX) * 1000 / dt
            lastX = m.x
            lastT = now
            if (!dragging) {
                if (Math.abs(m.x - pressX) < KitTheme.touchSlop)
                    return
                dragging = true
                preventStealing = true
            }
            const out = m.y < -40 || m.y > height + 40
            if (out !== cancelled) {
                cancelled = out
                if (out) {
                    platter.animateTo(root.currentIndex * root._itemWidth)
                    return
                }
            }
            if (cancelled)
                return
            const w = root._itemWidth
            const px = Math.max(0, Math.min(root._stripWidth - w, stripX(m.x) - w / 2))
            platter.snapTo(px)
            const h = root._indexAt(px + w / 2)
            if (h !== hover) {
                hover = h
                KitHaptics.selection()
            }
        }
        onReleased: (m) => {
            if (dragging) {
                const wasCancelled = cancelled
                const i = hover
                const v = vx
                reset()
                if (wasCancelled)
                    platter.animateTo(root.currentIndex * root._itemWidth)
                else
                    root._select(i, v)
                return
            }
            reset()
            if (m.x >= 0 && m.x <= width && m.y >= 0 && m.y <= height)
                root._select(root._indexAt(stripX(m.x)), 0)
        }
        onCanceled: {
            reset()
            platter.animateTo(root.currentIndex * root._itemWidth)
        }
    }
}
