// SwipeRow - local copy of Kit SwipeActions with null-parent guards (the Kit one logs TypeErrors when
// its delegate is destroyed, e.g. on a model reset). See docs/core-requests/kit-notes.md; switch back later.
//   SwipeActions {
//       actions: [{ name: "delete", text: "Delete", color: KitTheme.red },
//                 { name: "flag", text: "Flag", color: KitTheme.orange }]
//       onTriggered: (name) => ...
//       ListRow { title: "Meeting notes" }
//   }
// Drive it from tests with open() / close() / trigger(name).
import QtQuick
import Tessera.Kit

Item {
    id: root
    property var actions: []
    property real actionWidth: 78
    property color background: KitTheme.groupedRowBackground
    property bool isLast: false             // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    default property alias content: holder.data
    readonly property real revealed: -spring.value
    readonly property bool opened: spring.target < 0
    readonly property real maxReveal: actions.length * actionWidth
    signal triggered(string name)

    implicitWidth: parent ? parent.width : 320
    implicitHeight: holder.childrenRect.height
    width: parent ? parent.width : implicitWidth
    height: implicitHeight
    // Clipped only while the row is off its rest position; the buttons are made the first time
    // the row moves or opens (most rows of a long list never do).
    clip: spring.value !== 0
    property bool _armed: false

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
        onValueChanged: if (value !== 0) root._armed = true
    }

    function open() { _armed = true; spring.animateTo(-maxReveal, 0) }
    function close() { spring.animateTo(0, 0) }
    function trigger(name) {
        KitHaptics.impact(KitHaptics.Medium)
        close()
        triggered(name)
    }

    // Action buttons sit behind the row, right aligned.
    Row {
        anchors.right: parent.right
        height: parent ? parent.height : 0
        visible: root.revealed > 0.5     // hidden at rest: no sliver behind the rounded corners
        Repeater {
            model: root._armed ? root.actions : []
            delegate: Rectangle {
                required property int index
                required property var modelData
                objectName: "swipeAction_" + modelData.name
                // The first action stretches while the row is pulled past the buttons.
                width: index === 0 ? Math.max(root.actionWidth, root.revealed - (root.actions.length - 1) * root.actionWidth)
                                   : root.actionWidth
                height: parent ? parent.height : 0
                topRightRadius: index === root.actions.length - 1 && root.isFirst ? root.cornerRadius : 0
                bottomRightRadius: index === root.actions.length - 1 && root.isLast ? root.cornerRadius : 0
                color: modelData.color !== undefined ? modelData.color : KitTheme.gray
                KitText {
                    anchors.centerIn: parent
                    text: modelData.text
                    color: Qt.color("white")
                    font.pixelSize: KitTheme.subheadline.pixelSize
                    font.weight: Font.Medium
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
            width: parent ? parent.width : 0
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
                const v = centroid.velocity.x
                const projected = KitMotion.project(spring.value, v)
                if (-spring.value > root.width * 0.62 && root.actions.length > 0) {
                    root.trigger(root.actions[0].name)
                } else if (projected < -root.maxReveal * 0.5 || spring.value < -root.maxReveal * 0.5) {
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
                spring.snapTo(Math.max(x, -root.width))
            }
        }
    }
}
