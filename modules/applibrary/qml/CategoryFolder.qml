// CategoryFolder — the full category, zooming in from the tapped mini cluster.
// Interruptible: `opened` retargets a spring; tapping outside closes it.
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool opened: false
    // The library's MaterialBackdrop (null: the panel blurs the wallpaper on its own).
    property Item sharedBackdrop: null
    property string title
    property var apps: []
    // Where the zoom starts, in this item's coordinates.
    property point origin: Qt.point(width / 2, height / 2)
    readonly property real progress: spring.value
    signal appActivated(string appId, Item iconItem)
    signal appHeld(string appId, Item iconItem)
    signal appDragStarted(string appId, point scenePoint)
    signal appDragMoved(point scenePoint)
    signal appDragEnded()
    signal closeRequested()

    // Motion constants (zoom + pull-to-dismiss).
    readonly property real startScale: 0.18        // panel scale at progress 0
    readonly property real panelWidth: 352         // 4 x 82 pt cells + padding
    readonly property real maxHeightFraction: 0.7
    readonly property real panelFadeRate: 1.6      // panel opacity ramps faster than the zoom
    readonly property real panelNudge: 20          // panel sits slightly above centre
    readonly property real dismissDistance: 140    // drag (pt) that counts as dismissing
    readonly property real dismissVelocity: 900    // pt/s fling that dismisses
    readonly property real dragFadeDistance: 360   // drag (pt) at which the dimmer is gone
    readonly property real dragShrink: 0.12        // scale lost over dragFadeDistance
    // Finger-tracked pull-down offset of the panel (pt); spring-returns on release.
    readonly property real dragOffset: dragSpring.value
    readonly property bool dragging: pull.active

    visible: spring.value > 0.002 || opened

    SpringValue { id: spring; preset: Motion.smooth }
    SpringValue { id: dragSpring; preset: Motion.smooth }
    readonly property real _dragFrac: Motion.clamp(dragSpring.value / dragFadeDistance, 0, 1)
    function _closeFromDrag(velocity: var): void {
        // Continue the finger's motion: the folder leaves downwards while shrinking.
        opened = false
        dragSpring.animateTo(0, velocity)
    }
    onOpenedChanged: spring.animateTo(opened ? 1 : 0)

    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
        opacity: Motion.clamp(spring.value, 0, 1) * (1 - root._dragFrac * 0.8)
        MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
    }

    Item {
        id: panel
        objectName: "folderPanel"
        // spec 10.4: 352 pt wide, up to 70 % of the screen tall, 4 columns on an 82 x 98 pitch
        readonly property real side: (root.width - width) / 2
        readonly property real cellW: (width - 2 * Theme.spacing.m) / Theme.grid.columns
        x: side
        width: Math.min(root.panelWidth, root.width - 2 * Theme.margin)
        height: Math.min(root.height * root.maxHeightFraction,
                         header.height + header.y + gridView.contentHeight + 2 * Theme.spacing.m)
        y: Math.max(Theme.safeArea.top + Theme.spacing.xxl, (root.height - height) / 2 - root.panelNudge)
        opacity: Motion.clamp(spring.value * root.panelFadeRate, 0, 1)
        transform: [Translate { y: Math.max(0, root.dragOffset) }, Scale {
            origin.x: root.origin.x - panel.x
            origin.y: root.origin.y - panel.y
            xScale: Motion.mix(root.startScale, 1, spring.value) * (1 - root._dragFrac * root.dragShrink)
            yScale: xScale
        }]

        MouseArea { anchors.fill: parent }   // taps on the panel background do not close
        // Pull down to dismiss, 1:1 with the finger. Only starts when the grid
        // is scrolled to its top so scrolling inside the folder still works.
        DragHandler {
            id: pull
            objectName: "folderPull"
            target: null
            xAxis.enabled: false
            enabled: root.opened && gridView.atYBeginning
            onActiveChanged: {
                if (active) {
                    dragSpring.snapTo(Math.max(0, dragSpring.value))
                } else {
                    // SpringValue keeps the last tracked velocity; a finger that rested
                    // before lifting must not fling (and a test's instant moves must not either).
                    const v = Date.now() - pull.lastMove < 80 ? dragSpring.velocity : 0
                    if (dragSpring.value > root.dismissDistance || v > root.dismissVelocity) {
                        Haptics.impact(0)
                        root._closeFromDrag(v)
                        root.closeRequested()
                    } else {
                        dragSpring.animateTo(0)
                    }
                }
            }
            property double lastMove: 0
            onTranslationChanged: {
                lastMove = Date.now()
                if (active)
                    dragSpring.snapTo(Math.max(0, translation.y))
            }
        }
        Material {
            anchors.fill: parent
            backdrop: root.sharedBackdrop
            source: Backdrops.wallpaper
            kind: "overlay"
            radius: Theme.radius.folder
        }
        ShellText {
            id: header
            objectName: "folderTitle"
            x: Theme.spacing.xl
            y: Theme.spacing.l
            width: parent.width - 2 * Theme.spacing.xl
            height: 34
            text: root.title
            font: Theme.title3
            color: Theme.onWallpaper
        }
        GridView {
            id: gridView
            objectName: "folderGrid"
            anchors {
                top: header.bottom
                topMargin: Theme.spacing.xs
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: Theme.spacing.m
                rightMargin: Theme.spacing.m
                bottomMargin: Theme.spacing.m
            }
            clip: true
            cellWidth: panel.cellW
            cellHeight: Theme.iconSize.app + 38
            boundsBehavior: Flickable.StopAtBounds
            model: root.apps
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                width: gridView.cellWidth
                height: gridView.cellHeight
                AppTile {
                    objectName: "folderApp" + cell.index
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.spacing.xs
                    width: parent.width
                    appId: cell.modelData.appId
                    size: Theme.iconSize.app
                    showLabel: true
                    onActivated: (id, item) => root.appActivated(id, item)
                    onHeld: (id, item) => root.appHeld(id, item)
                    onDragStarted: (id, p) => root.appDragStarted(id, p)
                    onDragMoved: (p) => root.appDragMoved(p)
                    onDragEnded: root.appDragEnded()
                }
            }
        }
    }
}
