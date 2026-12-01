// KitEditMenu - the capsule of text commands shown above (or below) a selection or caret.
// Used by KitTextField / KitTextArea; usable on its own for app-drawn selections:
//
//   KitEditMenu { id: menu; anchors.fill: parent      // a layer covering the window
//       onTriggered: (id) => ... }
//   menu.openAt([{id: "copy", text: "Copy"}, ...], centerX, selectionTop, selectionBottom)
//
// Placement (in the menu's parent coordinates): centred on centerX, clamped 8 pt inside;
// bottom edge 8 pt above selectionTop, or 8 pt below selectionBottom when there is no room
// above (visibleTop), or centred in the visible area when neither fits. Items that do not fit
// in the width minus 16 pt collapse behind a chevron that expands the menu into a list.
// objectNames: "editMenu" (the capsule), "editMenu_<id>", "editMenuMore".
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property var items: []                  // [{id, text, enabled}]
    property real visibleTop: 0             // e.g. below a status bar
    property real visibleBottom: height     // e.g. above a keyboard
    readonly property bool shown: _shown
    readonly property var itemTitles: items.map(it => it.text)
    readonly property alias capsule: capsule
    signal triggered(string id)
    // A press anywhere else while the menu is up (it still reaches what is below).
    signal pressedOutside(point p)

    // Local tokens (spec 2.19): capsule metrics and motion.
    readonly property QtObject metrics: QtObject {
        readonly property real height: 40
        readonly property real padding: 14
        readonly property real gap: 8
        readonly property real inset: 8
        readonly property real moreSize: 32
        readonly property real separatorHeight: 18
        readonly property real rowHeight: KitTheme.rowHeight
        readonly property real listWidth: 220
        readonly property var appear: ({ response: 0.3, dampingFraction: 0.85 })
    }

    property bool _shown: false
    property bool _expanded: false
    property real _cx: 0
    property real _top: 0
    property real _bottom: 0
    visible: _shown || fade.running || spring.running

    KitSpring {
        id: spring
        value: 0
        epsilon: 0.0005
        preset: root.metrics.appear
    }
    property real _fade: 1
    NumberAnimation { id: fade; target: root; property: "_fade"; to: 0; duration: KitMotion.fast }

    function openAt(list, centerX, selectionTop, selectionBottom) {
        items = list
        _cx = centerX
        _top = selectionTop
        _bottom = selectionBottom
        _expanded = false
        if (list.length === 0) {
            close()
            return
        }
        fade.stop()
        _fade = 1
        if (!_shown) {
            _shown = true
            spring.snapTo(0)
            spring.animateTo(1, 0)
        }
    }
    // Move without re-animating (the selection scrolled or changed).
    function moveTo(centerX, selectionTop, selectionBottom) {
        _cx = centerX
        _top = selectionTop
        _bottom = selectionBottom
    }
    function close() {
        if (!_shown)
            return
        _shown = false
        _expanded = false
        spring.stop()
        fade.from = _fade
        fade.start()
    }

    // ---- layout
    readonly property real _available: width - 2 * metrics.inset
    readonly property var _widths: {
        var out = []
        for (var i = 0; i < items.length; ++i) {

            out.push(Math.ceil(measure.advanceWidth(items[i].text)) + 2 * metrics.padding)
        }
        return out
    }
    // How many items fit in the capsule (the rest goes behind the chevron).
    readonly property int _fit: {
        var total = 0
        for (var i = 0; i < _widths.length; ++i)
            total += _widths[i]
        if (total <= _available)
            return _widths.length
        var w = metrics.moreSize + metrics.padding / 2
        for (var j = 0; j < _widths.length; ++j) {
            if (w + _widths[j] > _available)
                return Math.max(1, j)
            w += _widths[j]
        }
        return _widths.length
    }
    readonly property bool overflow: _fit < items.length
    function _offset(n) {
        var x = 0
        for (var i = 0; i < n && i < _widths.length; ++i)
            x += _widths[i]
        return x
    }
    FontMetrics { id: measure; font: KitTheme.callout }

    readonly property real _capsuleWidth: {
        if (_expanded)
            return Math.min(metrics.listWidth, _available)
        var w = 0
        for (var i = 0; i < _fit; ++i)
            w += _widths[i]
        return overflow ? w + metrics.moreSize + metrics.padding / 2 : w
    }
    readonly property real _capsuleHeight: _expanded ? items.length * metrics.rowHeight : metrics.height
    readonly property real _x: Math.max(metrics.inset, Math.min(width - metrics.inset - _capsuleWidth, _cx - _capsuleWidth / 2))
    readonly property real _y: {
        var above = _top - metrics.gap - _capsuleHeight
        if (above >= visibleTop)
            return above
        var below = _bottom + metrics.gap
        if (below + _capsuleHeight <= visibleBottom)
            return below
        return Math.max(visibleTop, (visibleTop + visibleBottom - _capsuleHeight) / 2)
    }
    readonly property bool placedBelow: _y > _top

    MouseArea {
        anchors.fill: parent
        enabled: root._shown
        onPressed: (m) => { m.accepted = false; root.pressedOutside(Qt.point(m.x, m.y)) }
    }

    Item {
        id: capsule
        objectName: "editMenu"
        x: root._x
        y: root._y
        width: root._capsuleWidth
        height: root._capsuleHeight
        opacity: Math.min(1, Math.max(0, spring.value)) * root._fade
        scale: 0.9 + 0.1 * Math.min(1.05, spring.value)
        transformOrigin: root.placedBelow ? Item.Top : Item.Bottom

        Rectangle {
            id: chrome
            anchors.fill: parent
            radius: root._expanded ? KitTheme.radius.medium : height / 2
            // Opaque: without a blur behind it a translucent capsule shows the text through.
            color: Qt.rgba(KitTheme.chromeFill.r, KitTheme.chromeFill.g, KitTheme.chromeFill.b, 1)
            border.width: KitTheme.hairline
            border.color: KitTheme.separator
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: KitTheme.shadow
                shadowVerticalOffset: 4
                shadowBlur: 0.6
            }
        }
        // A tap on the capsule never reaches what is below.
        MouseArea { anchors.fill: parent }

        // Capsule row (positions computed, not laid out a frame later).
        Item {
            visible: !root._expanded
            width: parent.width
            height: parent.height
            Repeater {
                model: root._expanded ? 0 : root._fit
                Item {
                    id: cell
                    required property int index
                    readonly property var entry: root.items[index]
                    readonly property bool enabledItem: entry.enabled === undefined || entry.enabled
                    objectName: "editMenu_" + entry.id
                    x: root._offset(index)
                    width: root._widths[index] || 0
                    height: parent.height
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: entry.text
                    Rectangle {
                        anchors.fill: parent
                        color: KitTheme.fill
                        visible: cellArea.pressed
                        radius: cell.index === 0 || (cell.index === root._fit - 1 && !root.overflow) ? height / 2 : 0
                    }
                    Text {
                        anchors.centerIn: parent
                        text: cell.entry.text
                        font: KitTheme.callout
                        color: cell.enabledItem ? KitTheme.label : KitTheme.tertiaryLabel
                    }
                    Rectangle {
                        visible: cell.index > 0
                        width: 1
                        height: root.metrics.separatorHeight
                        anchors.verticalCenter: parent.verticalCenter
                        color: KitTheme.separator
                    }
                    MouseArea {
                        id: cellArea
                        anchors.fill: parent
                        enabled: cell.enabledItem
                        onClicked: root.triggered(cell.entry.id)
                    }
                }
            }
            Item {
                objectName: "editMenuMore"
                visible: root.overflow
                x: root._offset(root._fit)
                width: root.metrics.moreSize + root.metrics.padding / 2
                height: parent.height
                Accessible.role: Accessible.Button
                Accessible.name: "More"
                Rectangle {
                    anchors.centerIn: parent
                    width: root.metrics.moreSize
                    height: width
                    radius: width / 2
                    color: moreArea.pressed ? KitTheme.secondaryFill : KitTheme.fill
                    KitIcon { anchors.centerIn: parent; name: "chevron-right"; size: 14; strokeWidth: 2.4; color: KitTheme.label }
                }
                MouseArea {
                    id: moreArea
                    anchors.fill: parent
                    onClicked: { KitHaptics.selection(); root._expanded = true }
                }
            }
        }

        // Expanded list (after the chevron).
        Item {
            visible: root._expanded
            width: parent.width
            height: parent.height
            Repeater {
                model: root._expanded ? root.items : []
                Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property bool enabledItem: modelData.enabled === undefined || modelData.enabled
                    objectName: "editMenu_" + modelData.id
                    y: index * root.metrics.rowHeight
                    width: parent.width
                    height: root.metrics.rowHeight
                    Rectangle { anchors.fill: parent; color: KitTheme.fill; visible: rowArea.pressed }
                    Text {
                        x: KitTheme.spacing.l
                        anchors.verticalCenter: parent.verticalCenter
                        text: rowItem.modelData.text
                        font: KitTheme.body
                        color: rowItem.enabledItem ? KitTheme.label : KitTheme.tertiaryLabel
                    }
                    Rectangle {
                        visible: rowItem.index > 0
                        width: parent.width
                        height: KitTheme.hairline
                        color: KitTheme.separator
                    }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        enabled: rowItem.enabledItem
                        onClicked: root.triggered(rowItem.modelData.id)
                    }
                }
            }
        }
    }
}
