// SwipeRow - local swipe actions for the conversation list (spec 2.4), until the Kit's
// SwipeActions has a leading side and hides its buttons at rest (kit-messages #2, #3).
//   SwipeRow {
//       leadingActions: [{ name: "read", text: "Read", color: KitTheme.blue, icon: Glyphs.bubble }]
//       actions: [{ name: "delete", text: "Delete", color: KitTheme.red, icon: Glyphs.trash }]
//       onTriggered: (name) => ...
//       ConversationRow { ... }
//   }
// Drag left reveals `actions` (trailing), drag right `leadingActions`. Past 60 % of the width
// the first action of that side covers the revealed area (light impact on crossing) and a
// release performs it. Tests drive it with open(side) / close() / trigger(name) / offset.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property var actions: []
    property var leadingActions: []
    property color background: KitTheme.background
    property bool isLast: false             // forwarded by GroupedListView / ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    default property alias content: holder.data
    readonly property real offset: spring.value
    readonly property bool opened: spring.target !== 0
    readonly property real trailingWidth: _sideWidth(actions)
    readonly property real leadingWidth: _sideWidth(leadingActions)
    readonly property real fullThreshold: width * 0.6
    readonly property bool dragging: drag.active
    property bool _full: false
    signal triggered(string name)

    implicitWidth: parent ? parent.width : 320
    implicitHeight: holder.childrenRect.height
    width: parent ? parent.width : implicitWidth
    height: implicitHeight
    // Clipped only while the row is off its rest position; the buttons are made the first time
    // the row moves or opens (most rows of a long list never do).
    clip: spring.value !== 0
    property bool _armed: false

    function _sideWidth(list) {
        let w = 0
        for (const a of (list || []))
            w += Math.max(MessagesTokens.swipeButtonWidth, a.textWidth || 0)
        return w
    }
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

    KitSpring {
        id: spring
        preset: KitMotion.snappy
        onValueChanged: if (value !== 0) root._armed = true
    }

    function open(side) {
        _armed = true
        if (side === "leading" && leadingActions.length > 0)
            spring.animateTo(leadingWidth, 0)
        else if (actions.length > 0)
            spring.animateTo(-trailingWidth, 0)
    }
    function close() { _full = false; spring.animateTo(0, 0) }
    function trigger(name) {
        KitHaptics.impact(KitHaptics.Medium)
        close()
        triggered(name)
    }

    // Trailing buttons, right aligned; the first one stretches over a full swipe.
    Row {
        id: trailingRow
        anchors.right: parent.right
        height: parent.height
        visible: spring.value < -0.5          // nothing drawn at rest
        layoutDirection: Qt.RightToLeft
        Repeater {
            model: root._armed ? root.actions : []
            delegate: SwipeButton {
                required property int index
                required property var modelData
                action: modelData
                height: trailingRow.height
                width: {
                    const revealed = -spring.value
                    const base = Math.max(MessagesTokens.swipeButtonWidth, modelData.textWidth || 0)
                    const share = revealed * base / Math.max(1, root.trailingWidth)
                    if (index === 0 && root._full)
                        return revealed
                    return root._full ? 0 : Math.max(share, 0)
                }
                // The first action is the one nearest the content (rightmost in RTL = leftmost visually).
                onActivated: root.trigger(modelData.name)
            }
        }
    }
    Row {
        id: leadingRow
        anchors.left: parent.left
        height: parent.height
        visible: spring.value > 0.5
        Repeater {
            model: root._armed ? root.leadingActions : []
            delegate: SwipeButton {
                required property int index
                required property var modelData
                action: modelData
                height: leadingRow.height
                width: {
                    const revealed = spring.value
                    const base = Math.max(MessagesTokens.swipeButtonWidth, modelData.textWidth || 0)
                    const share = revealed * base / Math.max(1, root.leadingWidth)
                    if (index === 0 && root._full)
                        return revealed
                    return root._full ? 0 : Math.max(share, 0)
                }
                onActivated: root.trigger(modelData.name)
            }
        }
    }

    component SwipeButton: Rectangle {
        id: button
        property var action: ({})
        signal activated()
        objectName: "swipeAction_" + (action.name || "")
        clip: true
        color: action.color !== undefined ? action.color : KitTheme.gray
        Column {
            anchors.centerIn: parent
            spacing: KitTheme.spacing.xs
            KitIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: (button.action.icon || "") !== ""
                path: button.action.icon || ""
                size: 20
                color: MessagesTokens.onAccent
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: button.action.text || ""
                color: MessagesTokens.onAccent
                font.family: KitTheme.subheadline.family
                font.pixelSize: KitTheme.subheadline.pixelSize
                font.weight: Font.DemiBold
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: button.activated()
        }
    }

    Rectangle {
        // The row itself, slid over the buttons.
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
            xAxis.enabled: true
            yAxis.enabled: false
            dragThreshold: 10
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByAnything
            property real start
            onActiveChanged: {
                if (active) {
                    start = spring.value
                    return
                }
                const v = centroid.velocity.x
                const x = spring.value
                if (root._full) {
                    const list = x < 0 ? root.actions : root.leadingActions
                    root._full = false
                    if (list.length > 0)
                        root.trigger(list[0].name)
                    else
                        root.close()
                    return
                }
                if (x < 0 && root.actions.length > 0
                        && (-x > root.trailingWidth * 0.5 || v < -300) && v < 300) {
                    spring.animateTo(-root.trailingWidth, v)
                } else if (x > 0 && root.leadingActions.length > 0
                           && (x > root.leadingWidth * 0.5 || v > 300) && v > -300) {
                    spring.animateTo(root.leadingWidth, v)
                } else {
                    spring.animateTo(0, v)
                }
            }
            onTranslationChanged: {
                if (!active)
                    return
                let x = drag.start + translation.x
                if (x < 0 && root.actions.length === 0)
                    x = -KitMotion.rubberBand(-x, 40)
                if (x > 0 && root.leadingActions.length === 0)
                    x = KitMotion.rubberBand(x, 40)
                const w = root.width
                if (Math.abs(x) > w)                         // past the row width: rubber band
                    x = Math.sign(x) * (w + (Math.abs(x) - w) * 0.55)
                const list = x < 0 ? root.actions : root.leadingActions
                const full = list.length > 0 && Math.abs(x) > root.fullThreshold
                if (full !== root._full) {
                    root._full = full
                    KitHaptics.impact(KitHaptics.Light)
                }
                spring.snapTo(x)
            }
        }
    }
}
