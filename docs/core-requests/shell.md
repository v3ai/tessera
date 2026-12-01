# Shell requests

Things the shell implementation (impl/shell) needs from core and other modules, or found
broken there. The shell side is done and works around each one as described.

## Motion token for the light/dark cross-fade
- Status: open
- Need: `Motion.appearanceFade` (300 ms, 150 ms under Reduce Motion: a short fade is kept
  rather than dropped, foundations 4.10).
- Why: the shell cross-fades the old frame over the new one when the appearance flips.
  Motion durations go to ~0 under Reduce Motion, which would drop the fade entirely.
- Proposed API: `readonly property int appearanceFade` on the Motion singleton, honouring
  `ShellState.reduceMotion` as above.
- Workaround meanwhile: `shell.appearanceFadeMs` in `shell/Main.qml`.

## Control Center tiles let mouse clicks through to the home screen (controlcenter)
- Status: open
- Need: a fix in `modules/controlcenter`: a mouse click on a tile (e.g. `appearanceTile`)
  also reaches the home screen underneath and can launch the app icon below it. Touch is fine.
- Why: tessera-shot `"mouse": true` taps, desktop runs (`scripts/run-nested.sh`) and QML
  tests that use `mouseClick` open apps by accident.
- Proposed API: none; the tile (or the panel background) should accept the mouse press.
- Workaround meanwhile: shell tests tap Control Center with `touchEvent`.

## Home indicator colour over the keyboard (appswitcher)
- Status: open
- Need: while `ShellState.keyboardVisible`, the home indicator should take its colour from
  the keyboard panel (light keys: dark indicator), not from the app behind it.
- Why: the shell now lifts the appswitcher slot above the keyboard (keyboard 4, K7); with a
  dark app and a light keyboard the light indicator is hard to see.
- Proposed API: appswitcher reads `ShellState.keyboardVisible` and `ShellState.darkMode`
  (the keyboard follows the system appearance) to pick the indicator colour.
- Workaround meanwhile: none, the indicator keeps the app's colour.

## Per-conversation mute for SMS notifications (kit-messages / notifications)
- Status: open
- Need: a way for the shell to know that a Messages conversation is muted.
- Why: `SmsNotifier` posts texts while Messages is closed (apps-comm 5.6); a muted
  conversation should not alert.
- Proposed API: Messages writes `<dataDir>/messages/muted.json` (array of normalized numbers,
  `SmsNotifier.normalize`), or uses `NotificationStore.setMuted("org.tessera.Messages/<key>")`
  if notifications grows per-group muting for apps that are not running.
- Workaround meanwhile: only the app-wide notification settings apply.

## Messages must declare MIME_TYPES and forward arguments to a running instance (kit-messages, kit)
- Status: open
- Need: `tessera_add_app(messages ... MIME_TYPES x-scheme-handler/sms x-scheme-handler/smsto)`
  (apps-comm M-2) and the Kit's single-instance runner forwarding the command line to the
  running instance (R-2).
- Why: tapping an SMS notification calls
  `AppModel.launchWithUrl("org.tessera.Messages", "--conversation=<number>")`, and the
  launcher's `OpenUri("sms:...")` needs a handler. Without `%u` in Exec the argument is
  dropped; without forwarding, a running app ignores it.
- Proposed API: `MIME_TYPES` / `MULTIPLE_URIS` in `tessera_add_app` (done on impl/shell).
- Workaround meanwhile: the notification still opens Messages, on its last screen.

## xdg_toplevel "suspended" state for apps that are not visible (core / compositor)
- Status: open
- Need: send the xdg-shell v6 `suspended` state to toplevels that are fully covered or in
  the switcher, so clients stop rendering (apps-media T33 asks for activated + suspended).
- Why: battery; apps keep drawing frames nobody sees.
- Proposed API: `AppWindowModel` sets suspended for windows that are not the foreground
  app and not visible in the switcher.
- Blocker: Qt 6.10's `QWaylandXdgShell` speaks xdg-shell up to v5 and has no suspended
  state. Needs a Qt update or a hand-written xdg_wm_base v6 implementation.
- Workaround meanwhile: `activated` is already sent by `AppWindowModel::configure`; frame
  callbacks are throttled by Qt for hidden surfaces only.

## Waking from suspend for scheduled alerts (services-system)
- Status: open
- Need: an RTC wake alarm (logind / `/sys/class/rtc/rtc0/wakealarm`, or systemd timer with
  `WakeSystem=`) set to the next `AlertScheduler` alert.
- Why: `org.tessera.Alerts` (SHELL-1) delivers alarms while the shell runs; a suspended
  phone sleeps through them.
- Proposed API: `Power.setWakeAlarm(qint64 msecsSinceEpoch)` (0 clears) in services; the
  shell would call it from `AlertScheduler::plan()`.
- Workaround meanwhile: Clock's systemd units stay the fallback for alarms.

## Setup greeting keeps animating after setup (setup)
- Status: open
- Need: `HelloPage`'s `GreetingWord { running: page.current }` must also require the
  assistant to be on screen (`running: page.current && assistant.visible`).
- Why: device bug W6 (GPU pinned at its maximum clock). `step` is 0 whenever setup is
  complete, so the hidden hello page cycles its words and drifts its glows forever: the
  idle home screen rendered ~50 frames/s (`shell.tst_idleframes`).
- Proposed API: none.
- Workaround meanwhile: `shell/Main.qml` binds the `greeting` item's `running` to false
  while the setup slot is invisible.

## Seconds hand springs while nobody can see it (widgets, homescreen)
- Status: open
- Need: `AnalogClock` springs `secondAngle` on every `Clock` tick (~25 frames per tick).
  It should spring only while the clock is on screen and jump (no Behavior) otherwise:
  page scrolled off (the default clock lives on Today, left of page 0), an app or the lock
  screen on top, display off, widget picker previews. Homescreen could expose an
  `onScreen` flag per page/widget host for this.
- Why: device bug W6. With the default layout every running app and the lock screen kept
  the shell rendering ~25 frames/s, once per second.
- Proposed API: `AnalogClock { property bool animated }` (default true) bound by
  `WidgetHost`/Today to "my page is the current page and home is not covered".
- Workaround meanwhile: `shell/Main.qml` (`holdHiddenClocks()`) sets the clock's
  `_ready` (which enables the Behavior) to false while home is covered or Today is
  scrolled off, re-evaluated on those changes and in edit mode.
