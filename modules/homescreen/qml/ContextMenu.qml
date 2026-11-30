// ContextMenu - the long-press quick actions of a home screen item: the item stays lifted
// above a dimmed (and, with GL, blurred) home screen and a material menu springs out of it.
import QtQuick
import Tessera.Core

Item {
    id: root

    // Scene rect of the pressed icon, and what to draw for it.
    property rect itemRect: Qt.rect(0, 0, 0, 0)
    property string appId: ""
    property var folderApps: []
    property bool isWidget: false
    // [{id, label, icon, destructive}]
    property var actions: []
    // 0..1, spring driven; the home screen blurs/dims with it.
    readonly property real shown: prog.value
    property bool open: false

    signal triggered(string actionId)
    signal dismissed()

    readonly property real menuWidth: 244
    readonly property real rowHeight: 46
    readonly property real menuHeight: actions.length * rowHeight
    readonly property bool below: itemRect.y + itemRect.height + 12 + menuHeight < height - Theme.safeArea.bottom - 8
    readonly property real menuX: Motion.clamp(itemRect.x + itemRect.width / 2 - menuWidth / 2, Theme.margin, width - menuWidth - Theme.margin)
    readonly property real menuY: below ? itemRect.y + itemRect.height + (isWidget ? 10 : 22) : itemRect.y - menuHeight - 10

    visible: prog.value > 0.002 || open
    enabled: open

    onOpenChanged: {
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
    }
    SpringValue { id: prog; preset: Motion.standard }

    // Scrim: tapping anywhere outside dismisses.
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.28)
        opacity: root.shown
    }
    function _onMenu(p) { return p.x >= menu.x && p.x <= menu.x + menu.width && p.y >= menu.y && p.y <= menu.y + menu.height }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => { if (!root._onMenu(point.position)) root.dismissed() }
    }
    DragHandler {   // a drag that starts outside the menu also dismisses
        target: null
        onActiveChanged: if (active && root.open && !root._onMenu(centroid.pressPosition)) root.dismissed()
    }

    // The lifted item.
    Item {
        id: lifted
        x: root.itemRect.x
        y: root.itemRect.y
        width: root.itemRect.width
        height: root.itemRect.height
        scale: 1 + 0.08 * root.shown
        visible: !root.isWidget
        AppIcon {
            anchors.fill: parent
            visible: root.appId.length > 0
            appId: root.appId
            size: parent.width
        }
        FolderIcon {
            anchors.fill: parent
            visible: root.appId.length === 0 && root.folderApps.length > 0
            apps: root.folderApps
            size: parent.width
        }
    }

    Item {
        id: menu
        objectName: "contextMenu"
        x: root.menuX
        y: root.menuY
        width: root.menuWidth
        height: root.menuHeight
        opacity: Math.min(1, root.shown * 1.6)
        scale: 0.55 + 0.45 * root.shown
        transformOrigin: root.below ? Item.Top : Item.Bottom

        Material {
            anchors.fill: parent
            kind: "thick"
            source: Backdrops.wallpaper
            radius: Theme.radius.large
        }
        Rectangle {   // the Material only blurs the wallpaper: veil the (already blurred) home screen below
            anchors.fill: parent
            radius: Theme.radius.large
            color: Theme.dark ? Qt.rgba(0.12, 0.12, 0.13, 0.6) : Qt.rgba(0.97, 0.97, 0.98, 0.6)
        }
        Column {
            anchors.fill: parent
            Repeater {
                model: root.actions
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    objectName: "menuAction_" + modelData.id
                    width: menu.width
                    height: root.rowHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: Theme.radius.medium
                        color: Theme.fill
                        opacity: tap.pressed ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.instant } }
                    }
                    Rectangle {
                        visible: row.index > 0
                        anchors.top: parent.top
                        x: Theme.spacing.l
                        width: parent.width - 2 * Theme.spacing.l
                        height: 0.5
                        color: Theme.separator
                    }
                    ShellText {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacing.l
                        anchors.right: glyph.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.label
                        font: Theme.body
                        color: row.modelData.destructive ? Theme.red : Theme.label
                    }
                    Icon {
                        id: glyph
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacing.l
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData.icon || ""
                        size: 20
                        color: row.modelData.destructive ? Theme.red : Theme.label
                    }
                    TapHandler {
                        id: tap
                        onTapped: {
                            Haptics.selection()
                            root.triggered(row.modelData.id)
                        }
                    }
                }
            }
        }
    }
}
