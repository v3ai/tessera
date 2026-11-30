// CategoryFolder — the full category, zooming in from the tapped mini cluster.
// Interruptible: `opened` retargets a spring; tapping outside closes it.
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool opened: false
    property string title
    property var apps: []
    // Where the zoom starts, in this item's coordinates.
    property point origin: Qt.point(width / 2, height / 2)
    readonly property real progress: spring.value
    signal appActivated(string appId, Item iconItem)
    signal closeRequested()

    visible: spring.value > 0.002 || opened

    SpringValue { id: spring; preset: Motion.smooth }
    onOpenedChanged: spring.animateTo(opened ? 1 : 0)

    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
        opacity: Motion.clamp(spring.value, 0, 1)
        MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
    }

    Item {
        id: panel
        objectName: "folderPanel"
        readonly property real side: Theme.margin
        readonly property real cellW: (width - 2 * Theme.spacing.m) / Theme.grid.columns
        x: side
        width: root.width - 2 * side
        height: Math.min(root.height - Theme.safeArea.top - Theme.safeArea.bottom - 2 * Theme.spacing.xxl,
                         header.height + header.y + gridView.contentHeight + 2 * Theme.spacing.m)
        y: Math.max(Theme.safeArea.top + Theme.spacing.xxl, (root.height - height) / 2 - 20)
        opacity: Motion.clamp(spring.value * 1.6, 0, 1)
        transform: Scale {
            origin.x: root.origin.x - panel.x
            origin.y: root.origin.y - panel.y
            xScale: Motion.mix(0.18, 1, spring.value)
            yScale: xScale
        }

        MouseArea { anchors.fill: parent }   // taps on the panel background do not close
        Material {
            anchors.fill: parent
            kind: "overlay"
            source: Backdrops.wallpaper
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
                }
            }
        }
    }
}
