# Requests from the Clock app

Local workarounds exist for everything below, so nothing blocks.

## Kit

1. **Wheel / time picker** (`WheelPicker`, `TimePicker`). The Kit has no date/time pickers ("Open gaps").
   Clock ships `apps/clock/qml/WheelPicker.qml` (snapping, wrap-around, per-row haptic tick, fade by distance,
   optional unit label) and `TimePicker.qml` (hour / minute / AM-PM). Proposed Kit API:
   `WheelPicker { model; value; wrap; unit; onMoved(i) }`, `TimePicker { hour; minute; use24h; onEdited }`,
   later a date wheel. Note for the port: a ListView with `StrictlyEnforceRange` ignores `contentY` set
   before its delegates exist and offsets rows by `originY`; the local file documents the workaround.
2. **Text field row.** `ListRow` cannot host an editable value ("Label"). Clock uses a plain `TextInput` in an
   `Item` row. Proposed: `ListRow { editable: true; text; placeholder; onEdited }`.
3. **Round button** (`RoundButton`: filled disc inside a ring, Start / Stop / Lap style) and **ring progress**
   (`TimerRing`): both local, candidates for the Kit.
4. **Tab container.** `TabBar` only draws the bar; Clock keeps four `NavigationStack`s alive with `visible`.
   A `TabView` that keeps pages alive and shares one `overlay` would remove that boilerplate.
5. **Fixed-width digits.** `font.features` / tabular figures are not exposed to QML text; `DigitsText` lays out
   one fixed-width cell per character. A `KitText { tabular: true }` would be simpler.
6. **Pause / play glyphs** for `KitIcons.js` (Clock draws them with `KitIcon { path }`).
7. **Binding-safe controls.** A control that assigns its own input property (`WheelPicker.value`) breaks an
   outer `value:` binding; Clock uses `Binding {}` elements. Worth a line in the Kit README.
8. **Per-app tint (KIT-1).** Clock is orange. `TabBar` paints the selection in `KitTheme.accent` with no
   override, so Clock ships `ClockTabBar.qml` (a copy with `tint`, same object names), and every
   `NavButton` sets `tint: KitTheme.orange`. Proposed: `AppWindow.tint` read by `TabBar`, `NavButton`,
   selection colours; then `ClockTabBar` goes and the explicit tints with it.

## Shell / platform

1. **Alarm wake-up and launch.** Clock writes systemd `--user` timers (`tessera-clock-alarm-<id>.timer`) that start
   `tessera-app-clock --alarm=<id>`. Needs from the shell/session:
   * `WAYLAND_DISPLAY` (and `XDG_RUNTIME_DIR`) imported into the systemd user manager, or a launcher
     (`tessera-launch <desktop-id> --alarm=<id>`) that the unit can call;
   * single-instance activation: if the app is already running, pass `--alarm=<id>` to it (D-Bus activation /
     `Application` interface from the `.desktop` file) instead of starting a second process;
   * an RTC wake service (a privileged helper, `rtcwake` or logind `WakeSystem=` capability) so a suspended
     phone wakes for the next alarm. A user manager cannot arm the RTC.
2. **Alert permission / priority.** An alarm must show over the lock screen and above other apps, bypass Do Not
   Disturb, and play at alarm volume. Proposed: a shell API (`org.tessera.Alerts` over D-Bus or a Wayland
   layer-shell role) the app calls with `{title, kind: alarm|timer, deadline}`; the shell raises the app and
   owns the sound, so alerts also work while the app is suspended.
3. **Notification actions.** The timer / alarm notification should carry `Stop` / `Snooze` actions
   (`org.freedesktop.Notifications` `actions`), and the notification service should keep a critical,
   persistent notification until acted upon.
4. **Timers in the background.** Same mechanism as alarms: a shell-owned timer service so countdowns survive
   the app being closed or killed under memory pressure.
5. **SwipeActions corner bleed.** The action colour behind a swipe row (red for Delete) shows as a faint pixel
   at the rounded outer corners of an inset grouped card (visible in the Alarms and Timers screenshots).
   Proposed: clip the action layer to the row's corner radius or reveal it only while the row is offset.
