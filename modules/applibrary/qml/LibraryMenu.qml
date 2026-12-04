// LibraryMenu - the long-press menu of an app in the App Library: "Open" and, when the app is on
// no home page, "Add to Home Screen". It springs out of the corner nearest the icon, below the
// icon in the upper half of the screen and above it in the lower half (rows read outward from
// the icon), and a tap outside closes it.
import QtQuick
import Tessera.Core

Item {
    id: root

    property bool open: false
    // The library's MaterialBackdrop (null: the menu blurs the wallpaper on its own).
    property Item sharedBackdrop: null
    property string appId: ""
    // Icon rect in this item's coordinates.
    property rect itemRect: Qt.rect(0, 0, 0, 0)
    // [{id, label, icon}] nearest-first.
    property var rows: []
    readonly property real shown: prog.value
    property int hoverIndex: -1

    signal triggered(string actionId)
    signal dismissed()

    readonly property real menuWidth: 250
    readonly property real rowHeight: 44
    readonly property real gap: 10
    readonly property real sideMargin: 16
    readonly property real cornerRadius: 14
    readonly property bool below: itemRect.y + itemRect.height / 2 < height / 2
    readonly property var displayRows: below ? rows : rows.slice().reverse()
    readonly property real menuHeight: rows.length * rowHeight
    readonly property bool anchorRight: itemRect.x + itemRect.width / 2 > width / 2
    readonly property real menuX: Motion.clamp(anchorRight ? itemRect.x + itemRect.width - menuWidth : itemRect.x,
                                               sideMargin, width - menuWidth - sideMargin)
    readonly property real menuY: below ? itemRect.y + itemRect.height + gap : itemRect.y - gap - menuHeight

    visible: prog.value > 0.002 || open
    enabled: open

    readonly property var openSpring: ({ response: 0.35, dampingFraction: 0.8 })
    readonly property var closeSpring: ({ response: 0.25, dampingFraction: 1.0 })
    SpringValue { id: prog; preset: root.openSpring }
    onOpenChanged: {
        hoverIndex = -1
        prog.preset = open ? openSpring : closeSpring
        if (ShellState.reduceMotion) prog.snapTo(open ? 1 : 0)
        else prog.animateTo(open ? 1 : 0)
    }

    // dim behind the menu, the icon stays visible above it
    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer                     // 0.35 black; the menu wants 0.25
        opacity: (0.25 / 0.35) * Motion.clamp(prog.value, 0, 1)
    }
    // the held icon, sharp above the dim
    AppIcon {
        objectName: "libraryMenuIcon"
        appId: root.appId
        x: root.itemRect.x
        y: root.itemRect.y
        size: root.itemRect.width
        visible: root.appId !== "" && root.itemRect.width > 0
        opacity: Motion.clamp(prog.value * 4, 0, 1)
    }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: (point) => {
            const p = point.position
            if (p.x < panel.x || p.x > panel.x + panel.width || p.y < panel.y || p.y > panel.y + panel.height)
                root.dismissed()
        }
    }

    Item {
        id: panel
        objectName: "libraryMenuPanel"
        x: root.menuX
        y: root.menuY
        width: root.menuWidth
        height: root.menuHeight
        opacity: Motion.clamp(prog.value, 0, 1)
        scale: root.open ? Motion.mix(0.3, 1, Motion.clamp(prog.value, 0, 1.2))
                         : Motion.mix(0.6, 1, Motion.clamp(prog.value, 0, 1))
        transformOrigin: root.below ? (root.anchorRight ? Item.TopRight : Item.TopLeft)
                                    : (root.anchorRight ? Item.BottomRight : Item.BottomLeft)

        Material {
            anchors.fill: parent
            backdrop: root.sharedBackdrop
            source: Backdrops.wallpaper
            kind: "thick"
            radius: root.cornerRadius
        }
        Column {
            anchors.fill: parent
            Repeater {
                model: root.displayRows
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    objectName: "libraryMenu_" + modelData.id
                    width: panel.width
                    height: root.rowHeight
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData.label
                    Accessible.onPressAction: root.triggered(modelData.id)
                    Rectangle {
                        anchors.fill: parent
                        visible: root.hoverIndex === row.index
                        color: Theme.fill
                        radius: root.cornerRadius
                    }
                    Rectangle {
                        visible: row.index > 0
                        width: parent.width
                        height: 0.5
                        color: Theme.separator
                    }
                    ShellText {
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.label
                        font: Theme.body
                        color: Theme.label
                    }
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData.icon
                        size: 20
                        color: Theme.label
                    }
                }
            }
        }
        // press, slide across rows (selection haptic per row), fire on lift
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            function rowAt(y: var): var { return y < 0 || y >= height ? -1 : Math.floor(y / root.rowHeight) }
            onPressed: (m) => root.hoverIndex = rowAt(m.y)
            onPositionChanged: (m) => {
                const i = m.x < 0 || m.x > width ? -1 : rowAt(m.y)
                if (i !== root.hoverIndex) {
                    if (i >= 0) Haptics.selection()
                    root.hoverIndex = i
                }
            }
            onReleased: {
                const i = root.hoverIndex
                root.hoverIndex = -1
                if (i >= 0 && i < root.displayRows.length) root.triggered(root.displayRows[i].id)
            }
            onCanceled: root.hoverIndex = -1
        }
    }
}
