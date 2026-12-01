# Tessera.Shell (shell) - composition, compositor, system wiring

Owned by the architect. `Main.qml` stacks the module slots (z-order in its header
comment), `Compositor.qml` is the Wayland server and output window, `main.cpp` the
`tessera` executable. C++ helpers in `src/` are QML types of `Tessera.Shell`; they
exist only to wire modules together and never form public API for modules
(modules must not `import Tessera.Shell`).

## Wiring done here

| What | Where | Spec |
|---|---|---|
| Status bar content colour follows what is behind it: `BackdropSampler` composites every slot under the bar band (underlay, search, switcher, lock screen, NC, call) and binds `StatusBar.backdropLuminance`; `lightBackdrop` uses hysteresis (dark above 0.62, light below 0.48). Resampled on state changes (lock, app, NC, search, switcher, folder, App Library, appearance, wallpaper, screen on), once at once and once after transitions settle; nothing per frame. | `src/backdropsampler.*`, `Main.qml` | overlays 3.4 |
| Texts while Messages is closed: `SmsNotifier` posts one notification per conversation on `Telephony.messageReceived` when no `org.tessera.Messages` window exists (title = vCard name or the number, body = text, appId Messages, category `im.received`; `hintsFor(id)` gives the D-Bus-style hints incl. `x-tessera-conversation`). Tap -> `AppModel.launchWithUrl(Messages, "--conversation=<key>")`. Never deletes modem SMS. Not handled yet: per-conversation mute (the shell cannot see Messages' settings). The argument reaches the app once Messages declares `MIME_TYPES` (Exec `%u`) and the Kit runner forwards it to a running instance (apps-comm R-2, M-2). | `src/smsnotifier.*`, `Main.qml` | apps-comm 5.6 |
| Home indicator over the keyboard: while `keyboardVisible` (unlocked, setup done, no NC/CC/power menu) the `appswitcher` slot moves from z 30 to 101, above the keyboard (100). Idle it only draws the indicator and the 24 pt bottom-edge strip, so keys keep their taps and a swipe from the bottom edge still goes home. | `Main.qml` | keyboard 4 (K7) |
| Light/dark cross-fade: `PressWatcher` sees every press in the output window (client surfaces too) without taking it; while a switch is likely (Control Center open, Settings app in front, setup running) each press refreshes a `live: false` ShaderEffectSource snapshot of the whole shell (clipped to nothing while idle). When `darkMode` flips within 1.5 s of that press, the snapshot fades out over the new look (300 ms ease-out, 150 ms under Reduce Motion). One snapshot serves one switch; other switches (schedule, scripts) are instant. | `src/presswatcher.*`, `Main.qml` | foundations 4.10 (F-18) |
| App-to-app launch: `ShellLauncher` owns `org.tessera.Shell` and exports `/org/tessera/Launcher` (`org.tessera.Launcher`: `Launch(s appId) -> b`, `OpenUri(s uri) -> s`, `OpenUriWith(s appId, s uri) -> b`, `HandlerFor(s uri) -> s`) on the session bus while tessera is the compositor (never in mock mode). The handler is the installed app whose `MimeType=` lists `x-scheme-handler/<scheme>`, the file's MIME type, a parent type or `<major>/*`; the URI goes through `AppModel.launchWithUrl` (Exec `%u`/`%U`), so launch animation, switcher card and usage stay the shell's. Refuses relative paths, control characters, URIs over 4096 chars and anything starting with `-`. Example: `gdbus call --session -d org.tessera.Shell -o /org/tessera/Launcher -m org.tessera.Launcher.OpenUri file:///home/user/Pictures/IMG_0001.jpg` | `src/shelllauncher.*`, `Main.qml` | apps-media T33 |
| Scheduled alerts while apps are closed: `AlertScheduler` owns `org.tessera.Alerts` and exports `/org/tessera/Alerts` (`Schedule(s appId, s alertId, s when, a{sv} options) -> b`, `Cancel(s, s) -> b`, `CancelAll(s) -> i`, `Pending(s) -> as`, signal `Fired(s appId, s alertId)`). `when` is ISO 8601, local wall-clock time without an offset; options `title`, `body`, `uri`, `repeat` (`""`, `daily`, `weekdays`, `weekly`), `urgent` (critical urgency, for alarms). Due alerts become notifications for the app (category `x-tessera.alert`, action "Open" -> `AppModel.launchWithUrl(appId, uri)`). Kept in `<dataDir>/alerts.json` (in memory in mock/ephemeral runs); after a restart alerts missed by up to 12 h fire late ("missed, 07:00"), older ones are skipped. Limits: 64 per app, 512 in all. Does not wake the phone from suspend (needs an RTC wake alarm; Clock's systemd units remain the fallback). Example: `gdbus call --session -d org.tessera.Alerts -o /org/tessera/Alerts -m org.tessera.Alerts.Schedule org.tessera.Clock alarm-1 2026-06-05T07:00:00 "{'title': <'Alarm'>, 'repeat': <'weekdays'>, 'urgent': <true>}"` | `src/alertscheduler.*`, `Main.qml` | apps-productivity SHELL-1 |
| Status bar tap: `shell.scrollToTop()` springs the topmost shell list (Notification Center, else search results) to its top. Apps get nothing (no protocol). | `Main.qml` | overlays 3.8 |

## Tests and screenshots

- `tests/tst_shell.qml` (slots, wake, idle inhibit, calls, status bar backdrop and tap, SMS notifications)
- `tests/tst_shellparts.cpp` (pure C++ helpers: luminance compositing, phone numbers, vCards, launcher URI checks and MIME candidates)
- `tests/tst_alerts.cpp` (alert occurrences incl. weekdays, refusals and limits, delivery as notifications and tap to open, repeats, persistence and missed alerts after a restart)
- `tests/tst_launcher_dbus.cpp` (`org.tessera.Launcher` and `org.tessera.Alerts` round trips on a private dbus-daemon; skipped without `dbus-daemon`)
- nested compositor ctests (`shell.nested_*`, see CMakeLists.txt)
- `screens/appearance-crossfade-mid.png`: Control Center, 100 ms after a tap on the
  appearance tile (GL): the light frame still shows through the dark one.
  `build/bin/tessera-shot --backend xvfb --state '{"locked":false,"setupComplete":true,"ccOpen":true}' --script '[{"wait":600},{"tap":[60,370]},{"wait":100},{"shot":"shell/screens/appearance-crossfade-mid.png"},{"wait":700},{"expect":{"darkMode":true,"appVisible":false}}]' --out /tmp/after.png`
- `screens/home-indicator-over-keyboard.png`: Notes (mock) with a grey stand-in for the
  keyboard panel (the host has no virtual keyboard plugin; script: create a 291 pt
  Rectangle in `Registry.object("slot.keyboard")` and set `ShellState.keyboardVisible`)
  - the indicator stays on top.
- `screens/statusbar-light-wallpaper.png`: home screen over a light (test) wallpaper,
  dark status bar content. None of the built-in wallpapers has a light top strip
  (all sample 0.06 - 0.45), so the script paints one:

```sh
build/bin/tessera-shot --backend xvfb --state '{"locked":false,"setupComplete":true}' --script '[
  {"js": "Qt.createQmlObject(\"import QtQuick; Rectangle { anchors.fill: parent; z: 1000; gradient: Gradient { GradientStop { position: 0; color: \\\"#F6F2EA\\\" } GradientStop { position: 1; color: \\\"#B9CCE0\\\" } } }\", Registry.object(\"slot.wallpaper\"), \"lightwall\")", "imports": ["Tessera.Core"]},
  {"wait": 1500}]' --out shell/screens/statusbar-light-wallpaper.png
```
