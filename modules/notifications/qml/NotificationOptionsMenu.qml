// NotificationOptionsMenu - the menu behind "Options" of a swiped notification
// (spec lockscreen.md 7.6): timed mutes, turn the app off, notification settings.
// Lives in an overlay layer of the list; `open(notification, anchor)` places it
// 8 pt under the anchor (or above it when it does not fit) and scales it in.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "optionsMenuLayer"

    property var notification: null
    // MaterialBackdrop the menu glass samples (null: it blurs on its own).
    property Item sharedBackdrop: null
    readonly property bool isOpen: notification !== null && !_closing
    readonly property string appKey: notification ? (notification.appKey || notification.group || "") : ""
    readonly property bool muted: appKey.length > 0 && NotificationStore.mutedApps.indexOf(appKey) >= 0
    readonly property Item menuItem: menu
    // Second step of "Turn off".
    property bool confirmTurnOff: false
    property bool _closing: false

    signal closed()

    visible: notification !== null

    function open(n: var, anchor: var): void {
        if (!n)
            return
        notification = n
        confirmTurnOff = false
        _closing = false
        var p = anchor ? anchor.mapToItem(root, 0, 0) : Qt.point(0, root.height / 2)
        var h = anchor ? anchor.height : 0
        var gap = NotificationActions.platterGap
        var below = p.y + h + gap
        menu.y = below + menu.implicitHeight <= root.height - Theme.spacing.xxl
                 ? below : Math.max(Theme.safeArea.top, p.y - gap - menu.implicitHeight)
        menu.originBelow = menu.y >= p.y
        grow.snapTo(0)
        grow.animateTo(1)
    }
    function close(): void {
        if (!notification || _closing)
            return
        _closing = true
        grow.animateTo(0)
    }

    SpringValue {
        id: grow
        preset: NotificationActions.menuSpring
        onSettled: if (root._closing && value < 0.02) {
            root.notification = null
            root._closing = false
            root.closed()
        }
    }

    // Taps outside the menu close it (and nothing below gets them).
    MouseArea {
        objectName: "optionsMenuCatcher"
        anchors.fill: parent
        onPressed: root.close()
    }

    Item {
        id: menu
        objectName: "optionsMenu"
        property bool originBelow: true
        x: root.width - NotificationActions.platterInset - width
        width: NotificationActions.menuWidth
        height: implicitHeight
        implicitHeight: rows.implicitHeight
        opacity: Motion.clamp(grow.value * 2, 0, 1)
        scale: 0.9 + 0.1 * grow.value
        transformOrigin: originBelow ? Item.TopRight : Item.BottomRight

        Material { anchors.fill: parent; backdrop: root.sharedBackdrop; kind: "thick"; radius: NotificationActions.menuRadius }

        Column {
            id: rows
            width: parent.width

            component MenuRow: Item {
                id: row
                property string label
                property bool destructive: false
                property bool last: false
                signal activated()
                width: rows.width
                height: NotificationActions.actionRowHeight
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Theme.spacing.xs
                    color: Theme.fill
                    visible: rowTap.pressed
                    radius: NotificationActions.menuRadius - Theme.spacing.xs
                }
                ShellText {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacing.l
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacing.l
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.label
                    elide: Text.ElideRight
                    font: Theme.body
                    color: row.destructive ? Theme.red : Theme.label
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 0.5
                    color: Theme.separator
                    visible: !row.last
                }
                TapHandler {
                    id: rowTap
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    enabled: root.isOpen
                    onTapped: row.activated()
                }
            }

            MenuRow {
                objectName: "optionMuteHour"
                visible: !root.confirmTurnOff
                label: qsTr("Mute for 1 hour")
                onActivated: {
                    NotificationStore.setMuted(root.appKey, NotificationStore.nowMs() + 3600 * 1000)
                    root.close()
                }
            }
            MenuRow {
                objectName: "optionMuteToday"
                visible: !root.confirmTurnOff
                label: qsTr("Mute for today")
                onActivated: {
                    NotificationStore.setMuted(root.appKey, NotificationActions.endOfToday())
                    root.close()
                }
            }
            MenuRow {
                objectName: "optionUnmute"
                visible: !root.confirmTurnOff && root.muted
                label: qsTr("Unmute")
                onActivated: {
                    NotificationStore.setMuted(root.appKey, false)
                    root.close()
                }
            }
            MenuRow {
                objectName: "optionTurnOff"
                visible: !root.confirmTurnOff
                label: qsTr("Turn off")
                onActivated: root.confirmTurnOff = true
            }
            MenuRow {
                objectName: "optionTurnOffConfirm"
                visible: root.confirmTurnOff
                destructive: true
                label: qsTr("Turn Off All Notifications")
                onActivated: {
                    NotificationActions.turnOff(root.appKey)
                    root.close()
                }
            }
            MenuRow {
                objectName: "optionSettings"
                last: true
                label: qsTr("Notification settings…")
                onActivated: {
                    var n = root.notification
                    root.close()
                    NotificationActions.openSettings(n)
                }
            }
        }
    }
}
