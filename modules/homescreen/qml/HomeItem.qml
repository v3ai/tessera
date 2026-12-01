// HomeItem - one top-level item of the home screen: an app icon, a folder icon or a widget,
// in the grid or in the dock. Private to HomeScreen; positioned by springs toward the slot
// the layout assigns it, or by the finger while it is being dragged.
import QtQuick
import QtQuick.Effects
import Tessera.Core
import Tessera.Widgets as W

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
    readonly property string widgetId: kind === "widget" ? widgetHost.widgetId : ""
    readonly property string title: kind === "app" ? (AppModel.app(appId).name || "")
                                  : kind === "folder" ? (itemData.name || "")
                                  : kind === "widget" ? ((W.WidgetCatalog.entry(widgetId) || {}).name || "") : ""
    readonly property int badge: editing ? 0 : (kind === "app" ? home.badgeFor(appId)
                                               : kind === "folder" ? home.folderBadge(itemData.apps) : 0)
    property alias iconBox: iconBox
    property alias widgetHost: widgetHost
    // The live widget item (WidgetStack for stacks), null for icons.
    readonly property Item widgetItem: widgetHost.item
    // Press feedback (the touch layer tells us which key is down).
    readonly property bool pressedDown: home.pressKey === key && !dragging
    // Drawn above the blurred home content (long-press peek / menu).
    readonly property bool lifted: home.liftKey === key && !dragging
    // Hidden while its app window is out (launch / close zoom).
    readonly property bool launchHidden: kind === "app" && home.launchHiddenApp === appId
    // Whether the item is (partly) visible: dock items always, grid items only while their page
    // is within the pager's current span (integer bounds, so paging does not re-evaluate this).
    readonly property bool onScreen: isDock || dragging || lifted || (page >= home.pageLo && page <= home.pageHi)

    // Scene x of the item (grid items live in the moving page layer).
    function sceneX() { return isDock ? x : x - home.pagerOffset }
    // Target in page-layer coordinates (grid) or absolute (dock).
    readonly property real targetX: !slot ? 0 : (isDock ? home.dockSlotX(slot.col, slot.dockCount)
                                                         : slot.page * home.width + home.gridX0 + slot.col * home.cellW)
    readonly property real targetY: !slot ? 0 : (isDock ? home.dockIconY : home.gridY0 + slot.row * home.rowH)
    // Touch area in item coordinates (the touch layer hit-tests with it).
    readonly property rect hitRect: kind === "widget" ? Qt.rect(widgetHost.x, widgetHost.y, widgetHost.width, widgetHost.height)
                                  : Qt.rect(0, 0, width, isDock ? home.iconSize : home.iconSize + 24)

    width: slot ? slot.w * home.cellW : 0
    height: slot ? slot.h * home.rowH : 0
    visible: slot !== null && onScreen
    z: dragging ? 100 : (kind === "widget" ? 0 : 1)
    // Grid items sit in the page layer, which scrolls with the pager as one node; the dock does not.
    x: dragging ? home.dragOrigin.x + (isDock ? 0 : home.pagerOffset) : sx.value
    y: dragging ? home.dragOrigin.y : sy.value
    // Lifted by a drag: 1.15; peeked by a long press: 0.95 -> 1 when the menu commits.
    scale: dragging ? 1.15 : (lifted ? 1 - 0.05 * home.peekProgress : 1.0)
    opacity: launchHidden ? 0 : (isDock ? home.dockOpacity : 1.0)
    Behavior on scale { SpringBehavior { preset: Motion.snappy } }

    // Accessibility (spec 12.1)
    Accessible.role: kind === "widget" ? Accessible.Grouping : Accessible.Button
    Accessible.name: kind === "folder" ? qsTr("%1 folder").arg(title)
                   : kind === "widget" && widgetId === "stack" ? qsTr("Stack") : title
    Accessible.description: kind === "folder" ? qsTr("%n apps", "", itemData.apps.length)
                          : kind === "widget" && widgetId === "stack" && widgetItem
                            ? ((W.WidgetCatalog.entry(widgetItem.widgetIds[widgetItem.currentIndex]) || {}).name || "")
                          : badge > 0 ? qsTr("%n notifications", "", badge) : ""
    Accessible.onPressAction: home.activate(key)

    property bool _placed: false
    SpringValue { id: sx; preset: Motion.snappy }
    SpringValue { id: sy; preset: Motion.snappy }

    function _go(sv, v) {
        if (!_placed || ShellState.reduceMotion || !item.visible) sv.snapTo(v)
        else sv.animateTo(v)
    }
    onTargetXChanged: if (!dragging) _go(sx, targetX)
    onTargetYChanged: if (!dragging) _go(sy, targetY)
    function _reparent() {
        if (lifted) parent = isDock ? home.liftDockLayer : home.liftLayer
        else parent = isDock ? home.dockLayer : home.pageLayer
    }
    onLiftedChanged: _reparent()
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

    // ------------------------------------------------------------------ jiggle (edit mode)
    // Each item rotates sinusoidally (+-1.8 deg icons, +-0.7 deg widgets) with its own period
    // (0.26 s +- 10 %) and phase, plus a +-0.5 pt bob; the amplitude ramps in over 150 ms.
    // Reduce motion: no jiggle, the items sit 2 pt higher instead.
    readonly property int seed: { let h = 0; for (let i = 0; i < key.length; ++i) h = (h * 31 + key.charCodeAt(i)) & 0xffff; return h }
    readonly property real jiggleDegrees: kind === "widget" ? 0.7 : 1.8
    readonly property bool jiggling: editing && !dragging && !ShellState.reduceMotion
    property real jigAmp: jiggling ? 1 : 0
    Behavior on jigAmp { SpringBehavior { preset: Motion.interactive } }
    property real jigPhase: 0
    NumberAnimation on jigPhase {
        running: item.jiggling && item.onScreen && item.visible
        from: 0; to: 2 * Math.PI
        loops: Animation.Infinite
        duration: Math.round(260 * (0.9 + 0.2 * ((item.seed % 97) / 96)))
    }
    readonly property real _phase0: (seed % 360) * Math.PI / 180
    readonly property real jigRotation: jigAmp * jiggleDegrees * Math.sin(jigPhase + _phase0)
    readonly property real jigBob: jigAmp * 0.5 * Math.cos(jigPhase + _phase0)
                                   - (editing && ShellState.reduceMotion && !dragging ? 2 : 0)

    // ------------------------------------------------------------------ app / folder
    Item {
        id: content
        objectName: "homeItemContent"
        anchors.fill: parent
        visible: item.kind === "app" || item.kind === "folder"
        rotation: item.jigRotation
        transform: Translate { y: item.jigBob }

        // Merge target: a platter appears behind the tile and grows to 1.2x.
        Rectangle {
            id: mergePlatter
            objectName: "mergePlatter"
            width: home.iconSize
            height: home.iconSize
            x: iconBox.x
            radius: Theme.radius.icon(home.iconSize)
            color: Qt.rgba(1, 1, 1, 0.32)
            opacity: item.mergeTarget ? 1 : 0
            scale: item.mergeTarget ? 1.2 : 0.9
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
        }

        Item {
            id: iconBox
            objectName: "homeIcon"
            width: home.iconSize
            height: home.iconSize
            x: (parent.width - width) / 2
            y: 0
            // lifted (menu or drag): soft shadow under the tile (GL only)
            layer.enabled: (item.dragging || (item.lifted && home.menuCommitted)) && home.effectsAvailable
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.25)
                shadowBlur: 0.6
                shadowVerticalOffset: 8
                autoPaddingEnabled: true
            }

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
                color: Qt.rgba(0, 0, 0, 0.2)
                opacity: item.pressedDown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: item.pressedDown ? 0 : Motion.fast } }
            }
            AppBadge {
                // centred on the top-right corner, 4 pt inward
                x: parent.width - 4 - width / 2
                y: 4 - height / 2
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
            width: Math.min(parent.width - 6, home.labelMaxWidth)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            maximumLineCount: 1
            text: item.title
            font: Theme.iconLabel
            color: Theme.onWallpaper
            // legibility on light wallpapers: a 1 pt dark drop
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.3)
            opacity: item.dragging || (item.lifted && home.menuCommitted) ? 0 : 1   // the lifted icon shows without its label
            Behavior on opacity { NumberAnimation { duration: Motion.instant } }
        }
    }

    // ------------------------------------------------------------------ widget
    WidgetHost {
        id: widgetHost
        objectName: "widgetHost"
        visible: item.kind === "widget"
        // the frame is 8 pt wider than the icons it covers and spans icon top to icon bottom
        x: (item.width - width) / 2
        y: 0
        width: item.kind === "widget" ? home.widgetWidth(item.slot.w) : 0
        height: item.kind === "widget" ? home.widgetHeight(item.slot.h) : 0
        live: item.onScreen
        widget: item.kind === "widget" ? item.itemData.widget : ""
        size: item.kind === "widget" ? item.itemData.size : "small"
        // the touch layer owns all input on the home screen (it pages stacks itself)
        enabled: false
        scale: item.pressedDown ? 0.97 : 1
        rotation: item.jigRotation
        transform: Translate { y: item.jigBob }
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
    }
    // A stack in the rightmost columns has no room for its indicator outside the tile.
    Binding {
        target: widgetHost.stack
        property: "indicatorInside"
        value: item.slot ? item.slot.col + item.slot.w >= 4 : false
        when: widgetHost.stack !== null
    }
    Binding {
        target: widgetHost.stack
        property: "visibleToUser"
        value: home.contentVisible && item.onScreen
        when: widgetHost.stack !== null
    }

    // Remove badge (edit mode): centred on the tile's top-left corner, 4 pt inward.
    Item {
        id: minus
        objectName: "minusBadge"
        readonly property bool shown: item.editing && !item.dragging && item.visible
        readonly property real cx: item.kind === "widget" ? widgetHost.x + 4 : iconBox.x + 4
        readonly property real cy: 4
        x: cx - width / 2
        y: cy - height / 2
        width: 22
        height: 22
        z: 2
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.3
        visible: opacity > 0.01
        rotation: item.jigRotation
        transform: Translate { y: item.jigBob }
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        Behavior on scale { SpringBehavior { preset: home.badgeSpring } }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Remove %1").arg(item.title)
        Accessible.onPressAction: home.requestRemove(item.key)

        Material {
            anchors.fill: parent
            kind: "thick"
            source: Backdrops.wallpaper
            radius: width / 2
            live: minus.visible
        }
        Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: Theme.label }
    }
    // Where a tap counts as "remove" (44 x 44 around the badge; checked by the touch layer).
    readonly property rect minusRect: Qt.rect(minus.cx - 22, minus.cy - 22, 44, 44)
}
