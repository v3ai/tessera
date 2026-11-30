// STUB — Tessera.Notifications / LockScreenNotifications. See ../README.md.
// The notification list used on the lock screen and inside the notification center.
import QtQuick
import Tessera.Core

ListView {
    id: list
    spacing: Theme.spacing.s
    clip: true
    model: NotificationStore.model
    leftMargin: Theme.spacing.m
    rightMargin: Theme.spacing.m

    delegate: Rectangle {
        required property string appName
        required property string summary
        required property string body
        width: list.width - 2 * Theme.spacing.m
        height: 72
        radius: Theme.radius.banner
        color: Qt.rgba(1, 1, 1, 0.22)
        Column {
            anchors.fill: parent
            anchors.margins: Theme.spacing.m
            spacing: 2
            ShellText { text: appName; font: Theme.caption1; color: Theme.onWallpaperSecondary; width: parent.width }
            ShellText { text: summary; font: Theme.headline; color: Theme.onWallpaper; width: parent.width }
            ShellText { text: body; font: Theme.subheadline; color: Theme.onWallpaper; width: parent.width }
        }
    }
    // TODO(notifications): grouping/stacks, swipe actions, material backgrounds, "Notification Center" header.
}
