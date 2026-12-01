// HomeItem - one top-level item of the home screen: an app icon, a folder icon or a widget,
// in the grid or in the dock. Private to HomeScreen; positioned by springs toward the slot
// the layout assigns it, or by the finger while it is being dragged.
import QtQuick
import Tessera.Core

Item {
    id: item

    required property string key
    property var home

    readonly property var slot: home.slotMap[key] ?? null
    readonly property var itemData: slot ? slot.item : null
    readonly property string kind: itemData ? itemData.type : ""
    readonly property bool isDock: slot ? slot.dock : false
    readonly property int page: slot ? slot.page : 0
    readonly property bool dragging: home.dragKey === key
    readonly property bool editing: ShellState.editMode
    readonly property bool mergeTarget: home.mergeTarget === key
    readonly property string appId: kind === "app" ? itemData.appId : ""
    readonly property string title: kind === "app" ? (AppModel.app(appId).name || "") : (kind === "folder" ? (itemData.name || "") : "")
    readonly property int badge: kind === "app" && !editing ? home.badgeFor(appId) : 0
    property alias iconBox: iconBox
    // Press feedback (the touch layer tells us which key is down).
    readonly property bool pressedDown: home.pressKey === key && !dragging
    // Whether the item is (partly) visible: dock items always, grid items only while their page
    // is within the pager's current span (integer bounds, so paging does not re-evaluate this).
    readonly property bool onScreen: isDock || dragging || (page >= home.pageLo && page <= home.pageHi)
    readonly property real dockStart: home.dockX0 + (home.dockSlots - (slot ? slot.dockCount : 0)) * home.cellW / 2

    // Scene x of the item (grid items live in the moving page layer).
    function sceneX() { return isDock ? x : x - home.pagerOffset }
    // Target in page-layer coordinates (grid) or absolute (dock).
    readonly property real targetX: !slot ? 0 : (isDock ? dockStart + slot.col * home.cellW
                                                         : slot.page * home.width + home.gridX0 + slot.col * home.cellW)
    readonly property real targetY: !slot ? 0 : (isDock ? home.dockIconY : home.gridY0 + slot.row * home.rowH)

    width: slot ? slot.w * home.cellW : 0
    height: slot ? slot.h * home.rowH : 0
    visible: slot !== null && onScreen
    z: dragging ? 100 : (kind === "widget" ? 0 : 1)
    // Grid items sit in the page layer, which scrolls with the pager as one node; the dock does not.
    x: dragging ? home.dragOrigin.x + (isDock ? 0 : home.pagerOffset) : sx.value
    y: dragging ? home.dragOrigin.y : sy.value
    scale: dragging ? 1.1 : 1.0
    opacity: dragging ? 0.94 : (isDock ? home.dockOpacity : 1.0)
    Behavior on scale { SpringBehavior { preset: Motion.snappy } }

    property bool _placed: false
    SpringValue { id: sx; preset: Motion.snappy }
    SpringValue { id: sy; preset: Motion.snappy }

    function _go(sv, v) {
        if (!_placed || ShellState.reduceMotion || !item.visible) sv.snapTo(v)
        else sv.animateTo(v)
    }
    onTargetXChanged: if (!dragging) _go(sx, targetX)
    onTargetYChanged: if (!dragging) _go(sy, targetY)
    function _reparent() { parent = isDock ? home.dockLayer : home.pageLayer }
    onIsDockChanged: {
        // keep the on-screen position when the item changes coordinate system
        if (!_placed) return
        const vis = sx.value - (wasDock ? 0 : home.pagerOffset)
        _reparent()
        sx.snapTo(vis + (isDock ? 0 : home.pagerOffset))
        wasDock = isDock
        _go(sx, targetX)
    }
    property bool wasDock: false
    // Hand the drop over to the springs: start where the finger left the item.
    onDraggingChanged: {
        if (dragging) return
        sx.snapTo(x)
        sy.snapTo(y)
        sx.preset = Motion.bouncy
        sy.preset = Motion.bouncy
        sx.animateTo(targetX)
        sy.animateTo(targetY)
        settleTimer.restart()
    }
    Timer { id: settleTimer; interval: 700; onTriggered: { sx.preset = Motion.snappy; sy.preset = Motion.snappy } }
    Component.onCompleted: {
        _reparent()
        wasDock = isDock
        sx.snapTo(targetX)
        sy.snapTo(targetY)
        _placed = true
    }

    // ------------------------------------------------------------------ app / folder
    Item {
        id: content
        anchors.fill: parent
        visible: item.kind === "app" || item.kind === "folder"
        // Edit mode: a subtle wiggle (+-1.5 deg), each item on its own period.
        readonly property int seed: { let h = 0; for (let i = 0; i < item.key.length; ++i) h = (h * 31 + item.key.charCodeAt(i)) & 0xffff; return h }
        // every item starts at its own point of the cycle, so the grid never rocks in unison
        property real jig: ((seed >> 5) % 61 - 30) / 20
        rotation: item.editing && !item.dragging ? jig : 0
        Behavior on rotation { enabled: !item.editing; SpringBehavior { preset: Motion.snappy } }
        SequentialAnimation {
            running: item.editing && !item.dragging && !ShellState.reduceMotion && item.onScreen && item.visible
            loops: Animation.Infinite
            NumberAnimation { target: content; property: "jig"; to: 1.5; duration: 100 + content.seed % 36; easing.type: Easing.InOutSine }
            NumberAnimation { target: content; property: "jig"; to: -1.5; duration: 100 + (content.seed >> 3) % 36; easing.type: Easing.InOutSine }
        }

        Item {
            id: iconBox
            objectName: "homeIcon"
            width: home.iconSize
            height: home.iconSize
            x: (parent.width - width) / 2
            y: 0
            scale: item.mergeTarget ? 1.18 : 1.0
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }

            AppIcon {
                anchors.fill: parent
                visible: item.kind === "app"
                appId: item.appId
                size: home.iconSize
            }
            FolderIcon {
                anchors.fill: parent
                visible: item.kind === "folder"
                apps: item.kind === "folder" ? item.itemData.apps : []
                size: home.iconSize
                live: item.onScreen
                highlighted: item.mergeTarget
            }
            Rectangle {   // press feedback: the tile darkens
                anchors.fill: parent
                radius: Theme.radius.icon(home.iconSize)
                color: Qt.rgba(0, 0, 0, 0.35)
                opacity: item.pressedDown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }
            AppBadge {
                x: parent.width - width * 0.62
                y: -height * 0.38
                count: item.badge
                scale: item.badge > 0 ? 1 : 0.4
                Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
            }
        }
        ShellText {
            objectName: "homeLabel"
            visible: !item.isDock && LiveSettings.homeLabels   // Settings > Home Screen > Show Labels
            anchors.top: iconBox.bottom
            anchors.topMargin: 5
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 6
            horizontalAlignment: Text.AlignHCenter
            text: item.title
            font: Theme.iconLabel
            color: Theme.onWallpaper
            opacity: item.dragging ? 0 : 1
        }
    }

    // ------------------------------------------------------------------ widget
    WidgetHost {
        id: widgetHost
        objectName: "widgetHost"
        visible: item.kind === "widget"
        // square cells shared with Tessera.Widgets (WidgetFrame.cell): the frame sits at the top of its span
        x: (item.width - width) / 2
        y: 0
        width: item.kind === "widget" ? home.widgetWidth(item.slot.w) : 0
        height: item.kind === "widget" ? home.widgetHeight(item.slot.h) : 0
        live: item.onScreen
        widget: item.kind === "widget" ? item.itemData.widget : "ClockWidget"
        size: item.kind === "widget" ? item.itemData.size : "small"
        // keep widgets inert: the touch layer owns all input on the home screen
        enabled: false
        scale: item.pressedDown ? 0.97 : 1
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
    }

    // Remove badge (edit mode).
    Rectangle {
        id: minus
        objectName: "minusBadge"
        readonly property bool shown: item.editing && !item.dragging && item.visible
        x: item.kind === "widget" ? widgetHost.x + 2 : iconBox.x - 6
        y: item.kind === "widget" ? widgetHost.y + 2 : -6
        width: 24
        height: 24
        radius: 12
        z: 2
        color: Qt.rgba(0.42, 0.42, 0.45, 0.92)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.25)
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.3
        visible: opacity > 0.01
        rotation: content.rotation
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
        Rectangle { anchors.centerIn: parent; width: 11; height: 2.5; radius: 1.25; color: "#FFFFFF" }
    }
    // Where a tap counts as "remove" (scene coordinates are checked by the touch layer).
    readonly property rect minusRect: Qt.rect(minus.x - 8, minus.y - 8, 40, 40)
}
