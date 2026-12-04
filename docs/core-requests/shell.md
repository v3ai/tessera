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
- Status: partly done in the shell (frame throttling); suspended itself blocked on Qt
- Need: send the xdg-shell v6 `suspended` state to toplevels that are fully covered or in
  the switcher, so clients stop rendering (apps-media T33 asks for activated + suspended).
- Why: battery; apps keep drawing frames nobody sees.
- Proposed API: `AppWindowModel` sets suspended for windows that are not the foreground
  app and not visible in the switcher.
- Blocker: Qt's `QWaylandXdgShell` (6.10 and 6.12) creates `xdg_wm_base` at version 1 and
  its `XdgToplevel::State` has no suspended (or tiled) value; raising the global version
  would not help since the state enum is fixed. Needs Qt support or a hand-written
  xdg_wm_base v6.
- Done meanwhile (shell, `src/framethrottle.*`): a surface whose views are all hidden
  (invisible, transparent, off screen, or the screen is off / locked) gets a placeholder
  primary view, so `QWaylandOutput` sends it no frame callbacks; it resumes when shown.
  Clients that pace on frame callbacks (all Qt and GTK apps, mpv, foot) stop drawing.
  Together with `activated` (already sent by `AppWindowModel::configure`) this is the
  equivalent of suspended. Logged as "tessera: window N frames paused (hidden)/resumed";
  covered by ctest `shell.nested_hidden_frames`.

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

## X11 apps need DISPLAY in the app launcher (core: AppModel)
- Status: done (`childEnvironment()` sets DISPLAY from TESSERA_X11_DISPLAY, else from `$XDG_RUNTIME_DIR/tessera-xwayland-display`)
- Need: `AppModel::childEnvironment()` sets `DISPLAY` to the value of the
  `TESSERA_X11_DISPLAY` environment variable when it is set (today it strips `DISPLAY`
  unconditionally, which is right for the host X server of a nested run).
- Why: the shell now runs xwayland-satellite on demand (`src/xwaylandsatellite.*`): at
  start it claims `:N` (lock file + `/tmp/.X11-unix/XN` + abstract socket) and exports
  `TESSERA_X11_DISPLAY=:N`. X11 apps launched from the Home Screen get no `DISPLAY` and
  fail to open; D-Bus/systemd activated apps already get it from the shell.
- Proposed change: in `childEnvironment()`, after removing the host variables,
  `if (auto d = qEnvironmentVariable("TESSERA_X11_DISPLAY"); !d.isEmpty()) env.insert("DISPLAY", d);`
- Workaround meanwhile: none for launcher starts; `exportActivationEnvironment` puts
  `DISPLAY` into the D-Bus and systemd activation environment on the device.

## Do not SIGTERM a shared client process on close (core: AppWindowModel)
- Status: done (`AppWindowModel.setSharedClientPid()`, set for satellite's pid in main.cpp; a client with other windows is not signalled either, the window only leaves the model)
- Need: `AppWindowModel::close()` must not send SIGTERM/SIGKILL to a client whose pid
  owns other windows, or that the shell marks as shared (xwayland-satellite serves every
  X11 window from one connection).
- Why: an X11 app that ignores WM_DELETE_WINDOW for `killTimeoutMs` would take every
  X11 app down with satellite. Wayland apps are unaffected.
- Proposed API: `AppWindowModel.setSharedClientPid(qint64 pid, bool)` (or a
  `Q_INVOKABLE`), checked in the close timer; for a shared client the close timer
  only drops the window from the model. The shell calls it with satellite's pid from
  `XWaylandSatellite::started`.
- Workaround meanwhile: the shell's `ProcessReaper` (swipe-away ends a process that has
  no window left) exempts satellite's pid; the core close timer is still a risk.

## Desktop apps whose minimum size exceeds the app area (core: AppSurfaceView)
- Status: done for width (`AppSurfaceView.fitScale`: a buffer wider than the view scales to its width, top-left aligned; height alone never scales, since the keyboard shortens app views)
- Need: when a client's committed buffer is larger than the configured app area (it
  ignored the size because of its own min size), scale it down to fit the app area
  (keep aspect, top-aligned) instead of cropping, and map input back.
- Why: the shell configures every toplevel to `Theme.appArea` with Maximized (ctest
  `shell.nested_desktop_min_size` checks a client asking for 1024x768 min still gets
  360x740), but some GTK3/X11 apps draw at their minimum anyway; today they are clipped
  at the right and bottom.
- Workaround meanwhile: none; most apps honour the maximized size.

## xdg_wm_base above v2 (Qt patch; issue #10)
- Status: v2 done in the shell (`ProtocolVersions`, `xdg_wm_base` target 2); v3 and up need Qt
- Need: `QWaylandXdgShell` registers the global with `init(compositor->display(), 1)`
  (qwaylandxdgshell.cpp, `QWaylandXdgShell::initialize()`), with no property to change it.
  Qt 6.12's generated bindings already carry the v6 interface tables, but the Qt classes
  implement only the v1 behaviour. The shell raises the advertised version to 2 by writing the
  global's version field (as it does for `wl_seat`); that is safe because v2 only adds the
  `tiled_*` values of `xdg_toplevel.state`, which no request or event needs to be added for.
  Per version, what a Qt patch would have to implement to go further:
  - v3: `xdg_positioner.set_reactive`, `set_parent_size`, `set_parent_configure`;
    `xdg_popup.reposition` and the `repositioned` event (the generated defaults only log that
    they are unimplemented, a client waiting for `repositioned` would wait forever).
  - v4: `xdg_toplevel.configure_bounds` (optional to send; clients cope without it).
  - v5: `xdg_toplevel.wm_capabilities` (send before the first configure; without it clients
    assume nothing is supported or everything, depending on the toolkit).
  - v6: `xdg_toplevel.state.suspended`, which `FrameThrottle` could send instead of (or next
    to) withholding frame callbacks, giving clients an explicit "not visible".
  Proposed API: `QWaylandXdgShell { property int version; }` (default 1, clamp to what Qt
  implements), plus the pieces above. xwayland-satellite 0.8 binds `2..=6`, so v2 starts it.
- Workaround meanwhile: v2 via `ProtocolVersions`; `tessera-xwayland` stands down (exit 0, one log
  line) when `wayland-info` shows `xdg_wm_base` v1.
