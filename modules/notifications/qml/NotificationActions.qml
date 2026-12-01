// NotificationActions (singleton) - what happens when the user taps a
// notification, shared by banners, the Notification Center and the lock screen.
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    id: actions

    // Local tokens (Theme has no equivalent yet, see docs/core-requests/notifications.md).
    readonly property color onAccent: Theme.onWallpaper
    readonly property color glass: Qt.rgba(1, 1, 1, 0.16)        // card on the dark veil
    readonly property color glassEdge: Qt.rgba(1, 1, 1, 0.12)
    readonly property color glassButton: Qt.rgba(1, 1, 1, 0.20)  // pills on the dark veil
    readonly property color glassPeek: Qt.rgba(1, 1, 1, 0.11)
    readonly property color glassPeekEdge: Qt.rgba(1, 1, 1, 0.08)
    readonly property color grabber: Qt.rgba(1, 1, 1, 0.55)
    readonly property real tileSize: 38         // app tile on a card
    readonly property real thumbSize: 44        // picture on the right of a card
    readonly property real pillHeight: 30
    readonly property real smallPillHeight: 26
    readonly property real swipeButtonWidth: 76
    readonly property real actionRowHeight: 44
    readonly property real groupHeaderHeight: 34
    readonly property real peekGap: 9
    readonly property real ncFooter: 56

    // A theme text style with another weight (the ramp only has one weight per style).
    function weighted(f, weight) {
        return Qt.font({ family: f.family, pixelSize: f.pixelSize, weight: weight, letterSpacing: f.letterSpacing })
    }

    // "5m ago" style label for a notification time, relative to the shell clock.
    function relativeTime(time) {
        if (!time)
            return ""
        var secs = Math.floor((Clock.now.getTime() - time.getTime()) / 1000)
        if (secs < 60)
            return qsTr("now")
        var mins = Math.floor(secs / 60)
        if (mins < 60)
            return qsTr("%1m ago").arg(mins)
        var hours = Math.floor(mins / 60)
        if (hours < 24)
            return qsTr("%1h ago").arg(hours)
        var days = Math.floor(hours / 24)
        return days === 1 ? qsTr("Yesterday") : qsTr("%1d ago").arg(days)
    }

    // Open the app behind a notification. `origin` is the icon item the launch
    // zoom starts from (any Item, may be null). Returns true when an app started.
    // While locked nothing opens yet: the app is parked in ShellState.pendingLaunchAppId,
    // the notification in NotificationStore.requestUnlock(), and the lock screen asks for
    // the passcode (if any), unlocks, launches the app and then runs the tap.
    function open(notification, origin) {
        if (!notification || !notification.id)
            return false
        if (origin)
            ShellState.launchOrigin = origin.mapToItem(null, 0, 0, origin.width, origin.height)
        if (ShellState.locked) {
            ShellState.pendingLaunchAppId = notification.appId || ""
            NotificationStore.requestUnlock(notification.id, "")
            return false
        }
        var launched = false
        if (notification.appId.length > 0) {
            ShellState.launchingAppId = notification.appId
            launched = AppModel.launch(notification.appId)
        }
        NotificationStore.activate(notification.id)
        ShellState.ncOpen = false
        return launched
    }
}
