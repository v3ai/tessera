// CategoryCard — a 2x2 cluster: three big icons plus a mini 2x2 of the rest.
// Tapping the mini cluster (or the title) of a category opens its folder.
import QtQuick
import Tessera.Core

Item {
    id: root
    property string cardId
    property string title
    property var apps: []
    // Suggestions / Recently Added: the small icons launch instead of opening a folder.
    property bool launchOnly: false

    signal appActivated(string appId, Item iconItem)
    signal folderRequested(string cardId, Item miniItem)

    readonly property real pad: 14
    readonly property real gap: 14
    readonly property real bigSize: (width - 2 * pad - gap) / 2
    readonly property real miniGap: 6
    readonly property real miniSize: (bigSize - miniGap) / 2
    readonly property var big: apps.slice(0, 3)
    readonly property var rest: apps.slice(3, 7)
    readonly property alias miniItem: mini

    implicitHeight: width + 24

    Item {
        id: box
        width: parent.width
        height: parent.width

        Material {
            anchors.fill: parent
            kind: "thin"
            source: Backdrops.wallpaper
            radius: Theme.radius.widget
        }
        Repeater {
            model: root.big
            delegate: AppTile {
                required property var modelData
                required property int index
                appId: modelData.appId
                size: root.bigSize
                width: root.bigSize
                x: root.pad + (index % 2) * (root.bigSize + root.gap)
                y: root.pad + Math.floor(index / 2) * (root.bigSize + root.gap)
                objectName: "bigIcon" + index
                onActivated: (id, item) => root.appActivated(id, item)
            }
        }
        // Mini 2x2 in the fourth cell.
        Item {
            id: mini
            objectName: "miniCluster"
            x: root.pad + root.bigSize + root.gap
            y: root.pad + root.bigSize + root.gap
            width: root.bigSize
            height: root.bigSize
            visible: root.rest.length > 0

            Repeater {
                model: root.rest
                delegate: AppTile {
                    required property var modelData
                    required property int index
                    appId: modelData.appId
                    size: root.miniSize
                    width: root.miniSize
                    x: (index % 2) * (root.miniSize + root.miniGap)
                    y: Math.floor(index / 2) * (root.miniSize + root.miniGap)
                    enabled: root.launchOnly
                    objectName: "miniIcon" + index
                    onActivated: (id, item) => root.appActivated(id, item)
                }
            }
            TapHandler {
                enabled: !root.launchOnly
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: root.folderRequested(root.cardId, mini)
            }
        }
    }
    ShellText {
        objectName: "cardTitle"
        anchors.top: box.bottom
        anchors.topMargin: 6
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        font: Theme.iconLabel
        color: Theme.onWallpaper
        TapHandler {
            enabled: !root.launchOnly
            onTapped: root.folderRequested(root.cardId, mini)
        }
    }
}
