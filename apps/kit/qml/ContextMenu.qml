// ContextMenu - a menu that pops up at a long press, over a blurred backdrop.
//
//   Item { id: appContent  /* the whole app UI */
//       ListRow { onLongPressed: (x, y) => menu.popupFrom(this, x, y) } }
//   ContextMenu { id: menu; anchors.fill: parent
//       items: [{ text: "Copy", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }]
//       onTriggered: (index) => ... }
//
// Inside an AppWindow the menu moves into the overlay layer and blurs the window content by
// itself; set `backdropSource` (a sibling, never an ancestor) to blur something else. Without
// a source (or on the software renderer) a plain dim is used. Rows are "menuItem<i>".
// Per-row menus: menu.popupFrom(item, x, y, [{ text: "Reply" }, ...]).
import QtQuick

Overlay {
    id: root
    property var items: []
    property Item backdropSource: null
    // Rows of the menu that is open now: the `items` property, or the list given to popupFrom().
    property var _active: items
    readonly property Item _blurSource: backdropSource ? backdropSource : windowContent
    readonly property bool presented: _shown
    signal triggered(int index)
    signal dismissed()

    property bool _shown: false
    property real _px: width / 2
    property real _py: height / 2
    visible: _shown || spring.running || spring.value > 0.001

    KitSpring {
        id: spring
        value: 0
        epsilon: 0.0005
        response: 0.32
        dampingFraction: 0.78
    }

    // Pop up at (x, y) given in `item` coordinates (e.g. the touch point of a long press).
    // `rows` (optional) replaces `items` for this popup: [{text, icon, destructive}].
    function popupFrom(item, x, y, rows) {
        _attach()
        const p = item.mapToItem(root, x, y)
        popupAt(p.x, p.y, rows)
    }
    function popupAt(x, y, rows) {
        _attach()
        _active = rows !== undefined ? rows : items
        _px = x
        _py = y
        _shown = true
        KitHaptics.impact(KitHaptics.Medium)
        spring.snapTo(0)
        spring.animateTo(1, 0)
    }
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        spring.animateTo(0, 0)
        dismissed()
    }

    Item {
        anchors.fill: parent
        opacity: KitMotion.clamp(spring.value, 0, 1)
        Backdrop {
            objectName: "contextMenuBackdrop"
            anchors.fill: parent
            source: root._blurSource
        }
        MouseArea {
            anchors.fill: parent
            enabled: root._shown
            onClicked: root.dismiss()
        }
    }

    Rectangle {
        id: menu
        objectName: "contextMenuCard"
        width: 250
        height: col.height
        radius: KitTheme.radius.menu
        color: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
        clip: true
        // Open below the touch point when there is room, else above; keep inside the window.
        readonly property bool below: root._py + height + 16 < root.height - KitTheme.safeBottom
        x: KitMotion.clamp(root._px - width / 2, KitTheme.spacing.l, root.width - width - KitTheme.spacing.l)
        y: below ? root._py + 12 : Math.max(KitTheme.spacing.l, root._py - height - 12)
        opacity: KitMotion.clamp(spring.value * 1.4, 0, 1)
        // Reduce motion: fade only, no bloom.
        scale: KitMotion.reduced ? 1 : 0.7 + 0.3 * Math.min(spring.value, 1.08)
        transformOrigin: below ? Item.Top : Item.Bottom

        Column {
            id: col
            width: parent.width
            Repeater {
                model: root._active
                delegate: Item {
                    id: entry
                    required property int index
                    required property var modelData
                    objectName: "menuItem" + index
                    width: col.width
                    height: Math.max(46, itemLabel.implicitHeight + 2 * KitTheme.spacing.m)
                    Rectangle {
                        anchors.fill: parent
                        color: KitTheme.pressedFill
                        opacity: tap.pressed ? 1 : 0
                    }
                    Rectangle {
                        visible: entry.index > 0
                        width: parent.width
                        height: KitTheme.hairline
                        color: KitTheme.separator
                    }
                    KitText {
                        id: itemLabel
                        x: KitTheme.spacing.l
                        width: parent.width - 2 * KitTheme.spacing.l - 28
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: KitTheme.isAccessibilitySize ? Text.WordWrap : Text.NoWrap
                        text: modelData.text
                        color: modelData.destructive ? KitTheme.red : KitTheme.label
                    }
                    KitIcon {
                        visible: modelData.icon !== undefined
                        anchors.right: parent.right
                        anchors.rightMargin: KitTheme.spacing.l
                        anchors.verticalCenter: parent.verticalCenter
                        name: modelData.icon !== undefined ? modelData.icon : "info"
                        size: 20
                        color: modelData.destructive ? KitTheme.red : KitTheme.label
                    }
                    MouseArea {
                        id: tap
                        anchors.fill: parent
                        onClicked: {
                            KitHaptics.selection()
                            root.dismiss()
                            root.triggered(entry.index)
                        }
                    }
                }
            }
        }
    }
}
