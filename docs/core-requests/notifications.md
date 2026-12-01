# Core requests: notifications

## Unlock and open from the lock screen
- Status: adopted (`ShellState.pendingLaunchAppId` + `NotificationStore.requestUnlock / runPending / dropPending`; the lock
  screen consumes them)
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

## Wake the screen when a notification arrives while locked
- Status: open
- Need: when the phone is locked and the screen is off, a notification that is allowed to alert (`NotificationStore.banner(id)`: DND, mute and low urgency already applied) should light the screen briefly, like a call does.
- Why: today a message on a locked Fairphone is silent and the screen stays dark. The haptic now plays (NotificationBanners plays it on `banner` even while locked), but only power can wake the display (`PowerController.wakeForEvent()` is used for calls and touches only).
- Proposed API: power looks up `Registry` object "NotificationStore" and connects `banner(int)`; when `ShellState.locked` it calls `wakeForEvent()`. Alternative: a `ShellState`/Registry `wakeRequested(reason)` hook that notifications may emit.
- Workaround meanwhile: haptic only.

## xdg_activation_v1 in the compositor
- Status: open
- Need: the compositor implements `xdg_activation_v1` and offers an API to mint a token (e.g. `Compositor.activationToken(appId) -> string`) that is valid for the app a notification belongs to.
- Why: the notification server must send a real `ActivationToken` before `ActionInvoked` so the client can raise its window. We currently send a random UUID that no compositor will honour; clients that try to use it get nothing (placeholder, see the module README).
- Workaround meanwhile: `ActivationToken` carries a random placeholder; tapping a notification still launches/raises the app through `AppModel.launch`.

## Theme tokens for notification cards
- Status: open
- Need: Theme tokens for a translucent card on the dark veil (white at 0.16 / 0.20 / 0.12 alpha), the grabber (white 0.55) and the on-accent label colour; sizes for app tile (38), picture thumbnail (44) and pill height (30).
- Why: the module keeps them as local tokens in `NotificationActions` (singleton) to satisfy the "no hard-coded colours" rule; they belong in Theme so other overlays can share them.
- Workaround meanwhile: `NotificationActions.glass*`, `.tileSize`, `.thumbSize`, `.pillHeight`.

## Core status (core/requests wave)

- Unlock and open from the lock screen: **done.** `ShellState.pendingLaunchAppId` (see lockscreen.md).
- Badge counts on app icons: **done.** `Badges` singleton (see homescreen.md).
- Banner slot ordering: informational.
- Wake the screen when a notification arrives while locked: **done in the shell.** `shell/Main.qml` listens to `NotificationStore.banner(id)` (found through the Registry) and, when the phone is locked or blanked, calls `ShellState.requestWake("notification")`. Core also added `ShellState.requestWake(reason)` / `wakeRequested(reason)`, which the shell forwards to `PowerController.wakeForEvent()`. Notifications need no change.
- xdg_activation_v1: **deferred.** Qt 6.10's compositor module has no activation extension; needs a hand-written protocol extension.
- Theme tokens for notification cards: **done.** `Theme.veil.{card, cardEdge, cardPeek, cardPeekEdge, pill, grabber, onAccent, appTile, thumbnail, pillHeight}` and `Theme.badge.*`. `NotificationActions.glass*` etc. can forward to them.

## LiveSettings / settings keys for notifications (spec lockscreen.md CORE-2)
- Status: open
- Need: `LiveSettings.notificationPreviewsMode` ("always" | "whenUnlocked" | "never"; today `notificationPreviews` is a bool and
  maps the string "never" to true), and docs in docs/SETTINGS-KEYS.md for `notifications.previews` (tri-state, default
  "whenUnlocked", old bools accepted), `focus.allowTimeSensitive` (bool, default true),
  `notifications.apps.<app>.allow` written by the Options menu ("Turn off").
- Workaround meanwhile: `NotificationStore.previewsMode` / `previewsHidden` read `SettingsStore` directly.

## ShellState.ncShown (CORE-2)
- Status: open
- Need: `ShellState.ncShown` (0..1) written by the Notification Center while it moves, so the lock screen can draw the cover
  sheet (see lockscreen.md).
- Workaround meanwhile: the center draws its own sheet (`NotificationCenter.shown` is the same value, not shared).

## Haptics: spec conflict
- Status: informational
- docs/specs/lockscreen.md 14 asks for `impact(Light)` when a row crosses the full-swipe threshold and on group clear, and
  `selection()` on stack expand; docs/specs/motion.md 6.3 (M1) says no haptics for swipe away, clear and expand/collapse.
  The module follows motion.md (the newer, cross-module table) and keeps `selection()` when a row settles open and
  `impact(Medium)` when the long look opens.

