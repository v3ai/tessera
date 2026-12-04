// NotificationActions (singleton) - what happens when the user taps a
// notification, shared by banners, the Notification Center and the lock screen,
// plus the module's local tokens (see docs/core-requests/notifications.md).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    id: actions

    // ---- local tokens (spec lockscreen.md 2.1, 5.1, 6.2, 6.4, 7.2; Theme has no equivalent yet)
    readonly property color onAccent: Theme.veil.onAccent
    readonly property color glass: Theme.veil.card
    readonly property color glassEdge: Theme.veil.cardEdge
    readonly property color glassButton: Theme.veil.pill
    readonly property color glassPeek: Theme.veil.cardPeek
    readonly property color glassPeekEdge: Theme.veil.cardPeekEdge
    readonly property color grabber: Theme.veil.grabber
    readonly property real platterInset: 11          // side gap of every platter (371 wide on a 393 screen)
    readonly property real platterPadding: 14        // inner margin of a notification
    readonly property real platterGap: 8             // between platters / groups in a list
    readonly property real tileSize: 38              // app tile on a card
    readonly property real thumbSize: 38             // picture on the right of a card
    readonly property real thumbRadius: 8
    readonly property real minCardHeight: 68
    readonly property int collapsedBodyLines: 4
    readonly property real pillHeight: 30
    readonly property real smallPillHeight: 28       // "Show less", clear circle
    readonly property real swipeButtonWidth: 72
    readonly property real swipeButtonGap: 8
    readonly property real actionRowHeight: 44
    readonly property real groupHeaderHeight: 36
    readonly property real groupHeaderGap: 8
    readonly property real peekGap: 8                // visible strip of each stacked layer
    readonly property real peekInset: 10             // horizontal inset per stacked layer
    readonly property real menuWidth: 250
    readonly property real menuRadius: 14
    readonly property real ncFooter: 56
    readonly property real pressedScale: 0.97
    readonly property int clearConfirmMs: 3000       // two-step clear: second tap within this time
    // Springs (r, d): stack expand / collapse, card arrival, menus.
    readonly property var stackSpring: ({ response: 0.42, dampingFraction: 0.82 })
    readonly property var menuSpring: ({ response: 0.30, dampingFraction: 0.85 })
    readonly property var pressSpring: ({ response: 0.25, dampingFraction: 0.90 })
    // Urgency tags above the title.
    readonly property color urgentTag: Theme.red
    readonly property color timeSensitiveTag: Theme.orange

    // A theme text style with another weight (the ramp only has one weight per style).
    function weighted(f: var, weight: var): var {
        return Qt.font({ family: f.family, pixelSize: f.pixelSize, weight: weight, letterSpacing: f.letterSpacing })
    }

    // Timestamp of a card, relative to the shell clock: "now", "5m ago", "2h ago" (same day),
    // the time for earlier today, "Yesterday", the weekday within a week, then "3 Jun".
    function relativeTime(time: var): var {
        if (!time)
            return ""
        var now = Clock.now
        var secs = Math.floor((now.getTime() - time.getTime()) / 1000)
        if (secs < 60)
            return qsTr("now")
        var mins = Math.floor(secs / 60)
        if (mins < 60)
            return qsTr("%1m ago").arg(mins)
        var sameDay = time.getFullYear() === now.getFullYear() && time.getMonth() === now.getMonth()
                      && time.getDate() === now.getDate()
        var hours = Math.floor(mins / 60)
        if (sameDay && hours < 3)
            return qsTr("%1h ago").arg(hours)
        if (sameDay)
            return Qt.formatTime(time, Clock.use24h ? "H:mm" : "h:mm AP")
        var startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        var days = Math.ceil((startOfToday - time.getTime()) / 86400000)
        if (days <= 1)
            return qsTr("Yesterday")
        if (days < 7)
            return Qt.formatDate(time, "ddd")
        return Qt.formatDate(time, "d MMM")
    }

    // End of the current day on the store clock (for "Mute for today"), ms since the epoch.
    function endOfToday(): var {
        var now = new Date(NotificationStore.nowMs())
        return new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1).getTime()
    }

    // Settings > Notifications > <app> > Allow off (asked for from the Options menu).
    function turnOff(appKey: var): void {
        if (!appKey)
            return
        // app ids contain dots: path-list form, one segment each
        SettingsStore.setValueAt(["notifications", "apps", appKey, "allow"], false)
    }

    // Open the app behind a notification. `origin` is the icon item the launch
    // zoom starts from (any Item, may be null). Returns true when an app started.
    // While locked nothing opens yet: the app is parked in ShellState.pendingLaunchAppId,
    // the notification in NotificationStore.requestUnlock(), and the lock screen asks for
    // the passcode (if any), unlocks, launches the app and then runs the tap.
    function open(notification: var, origin: var): var {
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

    // Open Settings at the notification settings. Locked: the lock screen unlocks first
    // (passcode if any) and NotificationStore.runPending() opens the link.
    function openSettings(notification: var): var {
        if (ShellState.locked) {
            if (notification && notification.id)
                NotificationStore.requestUnlock(notification.id, "tessera:settings")
            return false
        }
        ShellState.ncOpen = false
        return SettingsLinks.open("notifications")
    }
}
