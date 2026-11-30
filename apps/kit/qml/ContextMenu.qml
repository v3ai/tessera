// ContextMenu - a menu that pops up at a long press, over a blurred backdrop.
//
//   Item { id: appContent  /* the whole app UI */
//       ListRow { onLongPressed: (x, y) => menu.popupFrom(this, x, y) } }
//   ContextMenu { id: menu; anchors.fill: parent; backdropSource: appContent
//       items: [{ text: "Copy", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }]
//       onTriggered: (index) => ... }
//
// The menu must be a SIBLING of the content it blurs (never its ancestor). Without
// `backdropSource` (or on the software renderer) a plain dim is used. Rows are "menuItem<i>".
import QtQuick

Item {
    id: root
    property var items: []
    property Item backdropSource: null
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
        response: 0.32
        dampingFraction: 0.78
    }

    // Pop up at (x, y) given in `item` coordinates (e.g. the touch point of a long press).
    function popupFrom(item, x, y) {
        const p = item.mapToItem(root, x, y)
        popupAt(p.x, p.y)
    }
    function popupAt(x, y) {
        _px = x
        _py = y
        _shown = true
        KitHaptics.impact(KitHaptics.Medium)
        spring.snapTo(0)
        if (KitMotion.reduced)
            spring.snapTo(1)
        else
            spring.animateTo(1, 0)
    }
    function dismiss() {
        if (!_shown)
            return
        _shown = false
        if (KitMotion.reduced)
            spring.snapTo(0)
        else
            spring.animateTo(0, 0)
        dismissed()
    }

    Item {
        anchors.fill: parent
        opacity: KitMotion.clamp(spring.value, 0, 1)
        Backdrop {
            anchors.fill: parent
            source: root.backdropSource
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
        radius: 14
        color: KitTheme.dark ? "#2C2C2E" : "#F6F6F8"
        clip: true
        // Open below the touch point when there is room, else above; keep inside the window.
        readonly property bool below: root._py + height + 16 < root.height - KitTheme.safeBottom
        x: KitMotion.clamp(root._px - width / 2, KitTheme.spacing.l, root.width - width - KitTheme.spacing.l)
        y: below ? root._py + 12 : Math.max(KitTheme.spacing.l, root._py - height - 12)
        opacity: KitMotion.clamp(spring.value * 1.4, 0, 1)
        scale: 0.7 + 0.3 * Math.min(spring.value, 1.08)
        transformOrigin: below ? Item.Top : Item.Bottom

        Column {
            id: col
            width: parent.width
            Repeater {
                model: root.items
                delegate: Item {
                    id: entry
                    required property int index
                    required property var modelData
                    objectName: "menuItem" + index
                    width: col.width
                    height: 46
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
                        x: KitTheme.spacing.l
                        width: parent.width - 2 * KitTheme.spacing.l - 28
                        anchors.verticalCenter: parent.verticalCenter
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
