// PullToRefresh - spinner above a Flickable; pull down past the threshold and release.
//   PullToRefresh { flickable: list; onRefresh: { fetch(); refreshing = true } }
//   ...later: refreshing = false
// Place it as a child of the Flickable's parent, it positions itself at the top edge.
import QtQuick

Item {
    id: root
    property Flickable flickable
    property bool refreshing: false
    property real threshold: 70
    // Distance the content is pulled below its resting top edge.
    readonly property real pull: flickable ? Math.max(0, -(flickable.contentY - flickable.originY + flickable.topMargin)) : 0
    readonly property real progress: KitMotion.clamp(pull / threshold, 0, 1)
    signal refresh()

    property bool _armed: false
    width: flickable ? flickable.width : 0
    height: 0
    y: flickable ? flickable.y + flickable.topMargin : 0
    z: 1

    Item {
        id: indicator
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.min(root.pull, root.threshold + 8) / 2 - height / 2 + 4
        width: 28
        height: 28
        opacity: root.refreshing ? 1 : root.progress
        visible: root.pull > 1 || root.refreshing
        Spinner {
            anchors.centerIn: parent
            size: 22
            running: root.refreshing
            visible: root.refreshing
        }
        KitIcon {
            anchors.centerIn: parent
            visible: !root.refreshing
            name: "arrow-down"
            size: 20
            color: KitTheme.secondaryLabel
            rotation: root.progress >= 1 ? 180 : 0
            Behavior on rotation { KitSpringBehavior { preset: KitMotion.snappy } }
        }
    }

    Connections {
        target: root.flickable
        function onDraggingChanged() {
            const f = root.flickable
            if (f.dragging) {
                root._armed = !root.refreshing
                return
            }
            if (root._armed && root.pull >= root.threshold && !root.refreshing) {
                KitHaptics.impact(KitHaptics.Light)
                root.refresh()
            }
            root._armed = false
        }
    }
}
