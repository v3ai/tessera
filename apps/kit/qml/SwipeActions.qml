// SwipeActions - wraps a row; dragging it left reveals trailing action buttons, a long
// swipe triggers the first one.
//   SwipeActions {
//       actions: [{ name: "delete", text: "Delete", color: KitTheme.red },
//                 { name: "flag", text: "Flag", color: KitTheme.orange }]
//       onTriggered: (name) => ...
//       ListRow { title: "Meeting notes" }
//   }
// Drive it from tests with open() / close() / trigger(name).
import QtQuick

Item {
    id: root
    property var actions: []
    property real actionWidth: 78
    property color background: KitTheme.bg("secondaryGrouped", root.Elevation.elevated)
    property bool isLast: false             // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    default property alias content: holder.data
    readonly property real revealed: -spring.value
    readonly property bool opened: spring.target < 0
    readonly property real maxReveal: actions.length * actionWidth
    // Dragged past this fraction of the row width, releasing runs the first action (full swipe).
    property real fullSwipeFraction: 0.55
    readonly property bool fullSwipeArmed: _beyond
    signal triggered(string name)

    property bool _beyond: false

    implicitWidth: parent ? parent.width : 320
    implicitHeight: holder.childrenRect.height
    width: parent ? parent.width : implicitWidth
    height: implicitHeight
    clip: true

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

    KitSpring {
        id: spring
        preset: KitMotion.snappy
    }

    function open() { spring.animateTo(-maxReveal, 0) }
    function close() { spring.animateTo(0, 0) }
    function trigger(name) {
        _beyond = false
        close()
        triggered(name)
    }

    // Action buttons sit behind the row, right aligned.
    Row {
        anchors.right: parent.right
        height: parent.height
        // Hidden at rest: on rounded cards the buttons would show as a coloured fringe at the corners.
        visible: root.revealed > 0.5
        Repeater {
            model: root.actions
            delegate: Rectangle {
                required property int index
                required property var modelData
                objectName: "swipeAction_" + modelData.name
                // The first action stretches while the row is pulled past the buttons.
                width: index === 0 ? Math.max(root.actionWidth, root.revealed - (root.actions.length - 1) * root.actionWidth)
                                   : root.actionWidth
                height: parent.height
                topRightRadius: index === root.actions.length - 1 && root.isFirst ? root.cornerRadius : 0
                bottomRightRadius: index === root.actions.length - 1 && root.isLast ? root.cornerRadius : 0
                color: modelData.color !== undefined ? modelData.color : KitTheme.gray
                KitText {
                    anchors.centerIn: parent
                    text: modelData.text
                    color: KitTheme.accentForeground
                    font: KitTheme.styleFont("subheadline", Font.Medium)
                    elide: Text.ElideNone
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.trigger(modelData.name)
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
        topLeftRadius: root.isFirst ? root.cornerRadius : 0
        topRightRadius: root.isFirst ? root.cornerRadius : 0
        bottomLeftRadius: root.isLast ? root.cornerRadius : 0
        bottomRightRadius: root.isLast ? root.cornerRadius : 0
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
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByAnything
            property real start
            onActiveChanged: {
                if (active) {
                    start = spring.value
                    return
                }
                // Release velocity tracked by the spring from the finger samples (0 after a rest).
                const v = spring.releaseVelocity()
                const projected = KitMotion.project(spring.value, v)
                if (root._beyond && root.actions.length > 0) {
                    root.trigger(root.actions[0].name)      // no extra haptic: the crossing had one
                } else if (projected < -root.maxReveal * 0.5) {
                    spring.animateTo(-root.maxReveal)
                } else {
                    spring.animateTo(0)
                }
            }
            onTranslationChanged: {
                if (!active)
                    return
                let x = drag.start + translation.x
                if (x > 0)
                    x = KitMotion.rubberBand(x, 80)
                spring.snapTo(Math.max(x, -root.width))
                // Full-swipe threshold: a light impact at each crossing, while the finger is down.
                const beyond = root.actions.length > 0 && -spring.value > root.width * root.fullSwipeFraction
                if (beyond !== root._beyond) {
                    root._beyond = beyond
                    KitHaptics.impact(KitHaptics.Light)
                }
            }
        }
    }
}
