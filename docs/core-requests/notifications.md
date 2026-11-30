# Core requests: notifications

## Unlock and open from the lock screen
- Status: open
- Need: a way for the lock screen to unlock and then continue into the notification's app (writes `ShellState.locked` are lockscreen/power only).
- Why: tapping a notification on the lock screen should ask to unlock and then open the app, like the common phone UIs. Today a tap there does nothing (NotificationActions.open returns false while locked).
- Proposed API: `ShellState.pendingLaunchAppId` (string, written by notifications, consumed by lockscreen after a successful unlock which then calls AppModel.launch), or a lockscreen signal `unlockRequested(string thenLaunchAppId)`.
- Workaround meanwhile: taps on the lock screen are ignored; the notification stays in the list.

## Badge counts on app icons
- Status: open
- Need: homescreen/applibrary show `NotificationStore.badgeCount(appId)` (or the `badges` map) as a red count bubble on the icon.
- Why: unread counts on the home screen.
- Proposed API: homescreen `import Tessera.Notifications` (DAG edge homescreen -> notifications) and bind `NotificationStore.badges[appId]`.
- Workaround meanwhile: none, the API exists and is tested in tst_notifications_dbus.

## Slot ordering of banners above the status bar
- Status: open
- Need: none now; banners (z 65) already sit above the status bar (z 60). Listed so the status bar owner knows the banner covers it while visible.
