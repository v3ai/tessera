// LockScreenNotifications - the notification list used on the lock screen and
// inside the Notification Center: notifications grouped by app, newest group
// first. Tap a stack to expand it, tap a card to open its app, swipe a card
// left for Mute / Clear, long-press a card to open it on a dimmed backdrop with its
// full text and action buttons.
//
// style "material" (default) draws frosted cards; "dark" is for lists that
// already sit on a dark veil (the Notification Center).
import QtQuick
import Tessera.Core

ListView {
    id: list
    objectName: "notificationList"

    property string style: "material"
    // MaterialBackdrop the cards and the options menu sample (the center passes its own;
    // null: every card blurs its backdrop on its own).
    property Item sharedBackdrop: null
    // What the cards sample: the given backdrop, else one of our own over `backdropSource` when
    // that is not the underlay (the lock screen's wallpaper). Without it every card captured
    // and blurred the underlay on its own, again on every frame of an unlock swipe.
    readonly property Item glass: sharedBackdrop ? sharedBackdrop : (ownBackdrop.active ? ownBackdrop : null)
    MaterialBackdrop {
        id: ownBackdrop
        parent: list.parent
        source: list.backdropSource
        active: list.visible && list.count > 0 && list.sharedBackdrop === null && list.style === "material"
                && list.backdropSource !== null && list.backdropSource !== Backdrops.underlay
        blur: Theme.materials.regular.blur
    }
    // Keys of the app groups the user expanded.
    property var expandedKeys: ({})
    readonly property real cardMargin: NotificationActions.platterInset
    readonly property Item optionsMenu: optionsLayer

    // An action button was tapped while the shell is locked. Nothing is sent to
    // the app: the owner of the lock screen decides (authenticate first, then
    // call NotificationStore.invokeAction).
    signal lockedActionRequested(int id, string key)

    function isExpanded(key: var): bool { return expandedKeys[key] === true }
    // Close every swiped-open row (but `keep`): a new swipe, scrolling, the menu closing.
    function closeRows(keep: var): void {
        for (var i = 0; i < list.count; ++i) {
            var cell = list.itemAtIndex(i)
            var g = cell ? cell.groupItem : null
            if (g)
                g.closeRows(keep)
        }
    }
    onMovementStarted: closeRows(null)
    // Expanded stacks collapse again on re-lock and when the center closes (6.3).
    function collapseAll(): void {
        expandedKeys = ({})
        closeRows(null)
        optionsLayer.close()
    }
    Connections {
        target: ShellState
        function onLockedChanged() { if (ShellState.locked) list.collapseAll() }
        function onNcOpenChanged() { if (!ShellState.ncOpen) list.collapseAll() }
    }
    function setExpanded(key: var, on: var): void {
        var next = Object.assign({}, expandedKeys)
        if (on)
            next[key] = true
        else
            delete next[key]
        expandedKeys = next
    }

    spacing: NotificationActions.platterGap
    clip: true
    model: NotificationStore.lockModel

    // History section header (spec lockscreen.md 11.3): "Notification Center" and a clear circle
    // that becomes a "Clear" capsule on the first tap and clears the history on the second.
    property bool showHistoryHeader: true
    property bool historyClearArmed: false
    readonly property real historyHeaderHeight: NotificationActions.groupHeaderHeight + NotificationActions.groupHeaderGap
    function clearHistory(): void {
        historyClearArmed = false
        var keys = []
        for (var i = 0; i < NotificationStore.historyModel.count; ++i)
            keys.push(NotificationStore.historyModel.get(i).groupKey)
        for (var k = 0; k < keys.length; ++k)
            NotificationStore.clearGroup(keys[k] + "#history")
    }
    Timer {
        interval: NotificationActions.clearConfirmMs
        running: list.historyClearArmed
        onTriggered: list.historyClearArmed = false
    }
    section.property: "history"
    section.delegate: Item {
        id: sectionItem
        required property string section
        readonly property bool isHistory: section === "true" && list.showHistoryHeader
        objectName: isHistory ? "historyHeader" : ""
        width: list.width
        height: isHistory ? list.historyHeaderHeight : 0

        // ListView sets the visibility of section items itself: hide the content one level down,
        // or the clear button of an empty "recent" header would sit over the first group's buttons.
        Item {
        anchors.fill: parent
        visible: sectionItem.isHistory
        ShellText {
            x: list.cardMargin + Theme.spacing.xs
            anchors.verticalCenter: clearCircle.verticalCenter
            text: qsTr("Notification Center")
            font: Theme.title3
            color: Theme.onWallpaper
        }
        Item {
            id: clearCircle
            objectName: "historyClear"
            readonly property real armedWidth: clearText.implicitWidth + 2 * Theme.spacing.m
            x: list.width - list.cardMargin - width
            y: (NotificationActions.groupHeaderHeight - height) / 2
            height: NotificationActions.smallPillHeight
            width: height + (armedWidth - height) * Math.max(0, arm.value)
            SpringValue { id: arm; preset: NotificationActions.menuSpring }
            Connections {
                target: list
                function onHistoryClearArmedChanged() { arm.animateTo(list.historyClearArmed ? 1 : 0) }
            }
            Material { anchors.fill: parent; backdrop: list.glass; kind: "ultraThin"; radius: height / 2 }
            Icon {
                anchors.centerIn: parent
                name: "window-close-symbolic"
                size: 12
                color: Theme.label
                opacity: 1 - arm.value
            }
            ShellText {
                id: clearText
                anchors.centerIn: parent
                text: qsTr("Clear")
                font: NotificationActions.weighted(Theme.footnote, Font.DemiBold)
                color: Theme.label
                opacity: arm.value
            }
            TapHandler {
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: {
                    if (list.historyClearArmed)
                        list.clearHistory()
                    else
                        list.historyClearArmed = true
                }
            }
        }
        }
    }
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: 400

    // ListView owns a delegate's x: the group sits inside a full-width wrapper.
    delegate: Item {
        id: cell
        required property var model
        readonly property Item groupItem: group
        width: list.width
        height: group.height

        NotificationGroup {
            id: group
            objectName: "notificationGroup"
            x: list.cardMargin
            width: cell.width - 2 * list.cardMargin
            group: cell.model
            style: list.style
            sharedBackdrop: list.glass
            expanded: list.isExpanded(cell.model.key)
            onToggled: (on) => list.setExpanded(cell.model.key, on)
            onOpenRequested: (notification, origin) => NotificationActions.open(notification, origin)
            onExpandRequested: (notification, origin) => list.showExpanded(notification, origin)
            onOptionsRequested: (notification, anchor) => optionsLayer.open(notification, anchor)
            onSwipeStarted: (row) => list.closeRows(row)
        }
    }

    // ---- long look (long press): blurred backdrop, the full card and its action menu (spec 8)
    readonly property var expandedNotification: longLook.notification
    readonly property bool expandedOpen: longLook.isOpen
    readonly property Item expandedCardItem: longLook.frameItem
    readonly property Item expandedScrimItem: longLook.backdropItem
    readonly property Item longLookItem: longLook
    // What the long look blurs behind it (the lock screen passes its wallpaper).
    property Item backdropSource: Backdrops.underlay

    function showExpanded(notification: var, origin: var): void {
        longLook.show(notification, origin)
    }
    function hideExpanded(): void {
        longLook.hide()
    }

    NotificationLongLook {
        id: longLook
        objectName: "expandedModal"
        parent: list.parent
        x: 0
        y: 0
        width: parent ? parent.width : 0
        height: parent ? parent.height : 0
        z: 100
        backdropSource: list.backdropSource
        onActionTriggered: (id, key) => {
            if (ShellState.locked)
                list.lockedActionRequested(id, key)
            else
                NotificationStore.invokeAction(id, key)
        }
        onBodyTapped: (n, iconItem) => NotificationActions.open(n, iconItem)
    }

    // Options menu of a swiped row (7.6), above the list like the expanded card.
    NotificationOptionsMenu {
        id: optionsLayer
        parent: list.parent
        x: 0
        y: 0
        width: parent ? parent.width : 0
        height: parent ? parent.height : 0
        z: 101
        sharedBackdrop: list.glass
        onIsOpenChanged: if (!isOpen) list.closeRows(null)
    }

    readonly property var _spring: Motion.qtSpring(Motion.snappy)
    displaced: Transition {
        SpringAnimation { properties: "y"; spring: list._spring.spring; damping: list._spring.damping; epsilon: 0.25 }
    }
    add: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal }
    }
    remove: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
    }
}
