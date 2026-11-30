// LockScreenNotifications - the notification list used on the lock screen and
// inside the Notification Center: notifications grouped by app, newest group
// first. Tap a stack to expand it, tap a card to open its app, swipe a card
// left for Mute / Clear.
//
// style "material" (default) draws frosted cards; "dark" is for lists that
// already sit on a dark veil (the Notification Center).
import QtQuick
import Tessera.Core

ListView {
    id: list
    objectName: "notificationList"

    property string style: "material"
    // Keys of the app groups the user expanded.
    property var expandedKeys: ({})
    readonly property real cardMargin: Theme.margin

    function isExpanded(key) { return expandedKeys[key] === true }
    function setExpanded(key, on) {
        var next = Object.assign({}, expandedKeys)
        if (on)
            next[key] = true
        else
            delete next[key]
        expandedKeys = next
    }

    spacing: Theme.spacing.m
    clip: true
    model: NotificationStore.lockModel
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: 400

    // ListView owns a delegate's x: the group sits inside a full-width wrapper.
    delegate: Item {
        id: cell
        required property var model
        width: list.width
        height: group.height

        NotificationGroup {
            id: group
            objectName: "notificationGroup"
            x: list.cardMargin
            width: cell.width - 2 * list.cardMargin
            group: cell.model
            style: list.style
            expanded: list.isExpanded(cell.model.key)
            onToggled: (on) => list.setExpanded(cell.model.key, on)
            onOpenRequested: (notification, origin) => NotificationActions.open(notification, origin)
        }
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
