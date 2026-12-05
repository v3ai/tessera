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
    // The library's MaterialBackdrop (null: the card blurs the wallpaper on its own).
    property Item sharedBackdrop: null

    signal appActivated(string appId, Item iconItem)
    signal appHeld(string appId, Item iconItem)
    signal appDragStarted(string appId, point scenePoint)
    signal appDragMoved(point scenePoint)
    signal appDragEnded()
    signal folderRequested(string cardId, Item miniItem)

    readonly property real pad: 14        // inner padding of the card
    readonly property real gap: 10        // gap between slots: a 158 pt card has 60 pt slots
    readonly property real miniSlop: 10   // extra tap margin around the mini cluster
    readonly property real bigSize: (width - 2 * pad - gap) / 2
    readonly property real miniGap: 8     // cluster: 2 x 2 icons of 26 pt in a 60 pt slot
    readonly property real miniSize: (bigSize - miniGap) / 2
    // Up to four apps fill all four slots (no cluster); more get three slots plus the cluster.
    readonly property bool hasCluster: apps.length > 4
    // Slot counts, not sliced arrays: the tiles are index-bound (tile i shows apps[i]), so a new
    // order changes their appId in place and the tiles keep their identity (no re-creation).
    readonly property int bigCount: Math.min(apps.length, hasCluster ? 3 : 4)
    // The apps in each slot group (informative; the tiles below do not bind to these arrays).
    readonly property var big: apps.slice(0, bigCount)
    readonly property var rest: apps.slice(3, 3 + restCount)
    readonly property int restCount: hasCluster ? Math.min(apps.length - 3, 4) : 0
    readonly property alias miniItem: mini

    implicitHeight: width + labelHeight
    readonly property real labelHeight: 36   // the label region below the card

    Accessible.role: Accessible.Grouping
    Accessible.name: root.title

    Item {
        id: box
        width: parent.width
        height: parent.width

        Material {
            anchors.fill: parent
            backdrop: root.sharedBackdrop
            source: Backdrops.wallpaper
            kind: "thin"
            radius: Theme.radius.widget
        }
        Repeater {
            model: root.bigCount
            delegate: AppTile {
                required property int index
                appId: root.apps[index] ? root.apps[index].appId : ""
                size: root.bigSize
                width: root.bigSize
                x: root.pad + (index % 2) * (root.bigSize + root.gap)
                y: root.pad + Math.floor(index / 2) * (root.bigSize + root.gap)
                objectName: "bigIcon" + index
                onActivated: (id, item) => root.appActivated(id, item)
                onHeld: (id, item) => root.appHeld(id, item)
                onDragStarted: (id, p) => root.appDragStarted(id, p)
                onDragMoved: (p) => root.appDragMoved(p)
                onDragEnded: root.appDragEnded()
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
            visible: root.restCount > 0

            Repeater {
                model: root.restCount
                delegate: AppTile {
                    required property int index
                    appId: root.apps[index + 3] ? root.apps[index + 3].appId : ""
                    size: root.miniSize
                    width: root.miniSize
                    x: (index % 2) * (root.miniSize + root.miniGap)
                    y: Math.floor(index / 2) * (root.miniSize + root.miniGap)
                    enabled: root.launchOnly
                    objectName: "miniIcon" + index
                    onActivated: (id, item) => root.appActivated(id, item)
                    onHeld: (id, item) => root.appHeld(id, item)
                    onDragStarted: (id, p) => root.appDragStarted(id, p)
                    onDragMoved: (p) => root.appDragMoved(p)
                    onDragEnded: root.appDragEnded()
                }
            }
        }
        // Whole bottom-right cell plus slop opens the folder (mini icons are
        // not individually tappable in category cards).
        Item {
            id: miniHit
            objectName: "clusterButton"
            x: mini.x - root.miniSlop
            y: mini.y - root.miniSlop
            width: mini.width + 2 * root.miniSlop
            height: mini.height + 2 * root.miniSlop
            enabled: !root.launchOnly && root.restCount > 0
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("More %1 apps").arg(root.title)
            Accessible.ignored: !enabled
            Accessible.onPressAction: root.folderRequested(root.cardId, mini)
            TapHandler {
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: root.folderRequested(root.cardId, mini)
            }
        }
    }
    ShellText {
        objectName: "cardTitle"
        anchors.top: box.bottom
        anchors.topMargin: Theme.spacing.s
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
