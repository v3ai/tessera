# Tessera.Shell (shell) - composition, compositor, system wiring

Owned by the architect. `Main.qml` stacks the module slots (z-order in its header
comment), `Compositor.qml` is the Wayland server and output window, `main.cpp` the
`tessera` executable. C++ helpers in `src/` are QML types of `Tessera.Shell`; they
exist only to wire modules together and never form public API for modules
(modules must not `import Tessera.Shell`).

## Wiring done here

| What | Where | Spec |
|---|---|---|
| Status bar content colour follows what is behind it: `BackdropSampler` composites every slot under the bar band (underlay, search, switcher, lock screen, NC, call) and binds `StatusBar.backdropLuminance`; `lightBackdrop` uses hysteresis (dark above 0.62, light below 0.48). Resampled on state changes (lock, app, NC, search, switcher, folder, App Library, appearance, wallpaper, screen on), soon after and once more after transitions settle; nothing per frame. The grab is a GPU readback, so it goes through `ReadbackGate` (core): never while a finger is down or a frame was drawn/animated in the last 100 ms; against starvation (video, game, long scroll) a readback waiting 1.5 s runs anyway, but with a finger down only after a 5 s hard cap (`forcedCount` counts these) (a late gate poll counts as busy, so a long frame mid-animation is not taken for rest). Results are remembered per `stateKey` (the shell-state combination under the bar); a state seen before (within `memoryMs`, 20 s, since widgets and clocks change on their own) is applied without a readback; the key holds home page, app in front (window id), lock, NC, CC, search, switcher, folder, App Library, edit mode, dark mode, screen on and call; wallpaper/appearance changes forget the memory. `LaunchSnapshots.capture` and `EdgeColorSampler`'s GPU grab use the same gate (`TESSERA_READBACK_GATE=0` turns it off to compare). Tests: `test_noReadbackWhileTouchIsActive`, `test_barSamplerRemembersStates`, core `tst_readbackgate`. | `src/backdropsampler.*`, `Main.qml` | overlays 3.4 |
| Texts while Messages is closed: `SmsNotifier` posts one notification per conversation on `Telephony.messageReceived` when no `org.tessera.Messages` window exists (title = vCard name or the number, body = text, appId Messages, category `im.received`; `hintsFor(id)` gives the D-Bus-style hints incl. `x-tessera-conversation`). Tap -> `AppModel.launchWithUrl(Messages, "--conversation=<key>")`. Never deletes modem SMS. Not handled yet: per-conversation mute (the shell cannot see Messages' settings). The argument reaches the app once Messages declares `MIME_TYPES` (Exec `%u`) and the Kit runner forwards it to a running instance (apps-comm R-2, M-2). | `src/smsnotifier.*`, `Main.qml` | apps-comm 5.6 |
| Home indicator over the keyboard: while `keyboardVisible` (unlocked, setup done, no NC/CC/power menu) the `appswitcher` slot moves from z 30 to 101, above the keyboard (100). Idle it only draws the indicator and the 24 pt bottom-edge strip, so keys keep their taps and a swipe from the bottom edge still goes home. | `Main.qml` | keyboard 4 (K7) |
| Light/dark cross-fade: `PressWatcher` sees every press in the output window (client surfaces too) without taking it; while a switch is likely (Control Center open, Settings app in front, setup running) each press refreshes a `live: false` ShaderEffectSource snapshot of the whole shell (clipped to nothing while idle). When `darkMode` flips within 1.5 s of that press, the snapshot fades out over the new look (300 ms ease-out, 150 ms under Reduce Motion), advanced per drawn frame by at most 33 ms, so a slow first frame in the new look cannot use up the fade (`test_appearanceFadeOutlastsASlowFrame`). One snapshot serves one switch; other switches (schedule, scripts) are instant. | `src/presswatcher.*`, `Main.qml` | foundations 4.10 (F-18) |
| App-to-app launch: `ShellLauncher` owns `org.tessera.Shell` and exports `/org/tessera/Launcher` (`org.tessera.Launcher`: `Launch(s appId) -> b`, `OpenUri(s uri) -> s`, `OpenUriWith(s appId, s uri) -> b`, `HandlerFor(s uri) -> s`) on the session bus while tessera is the compositor (never in mock mode). The handler is the installed app whose `MimeType=` lists `x-scheme-handler/<scheme>`, the file's MIME type, a parent type or `<major>/*`; the URI goes through `AppModel.launchWithUrl` (Exec `%u`/`%U`), so launch animation, switcher card and usage stay the shell's. Refuses relative paths, control characters, URIs over 4096 chars and anything starting with `-`. Example: `gdbus call --session -d org.tessera.Shell -o /org/tessera/Launcher -m org.tessera.Launcher.OpenUri file:///home/user/Pictures/IMG_0001.jpg` | `src/shelllauncher.*`, `Main.qml` | apps-media T33 |
| Scheduled alerts while apps are closed: `AlertScheduler` owns `org.tessera.Alerts` and exports `/org/tessera/Alerts` (`Schedule(s appId, s alertId, s when, a{sv} options) -> b`, `Cancel(s, s) -> b`, `CancelAll(s) -> i`, `Pending(s) -> as`, signal `Fired(s appId, s alertId)`). `when` is ISO 8601, local wall-clock time without an offset; options `title`, `body`, `uri`, `repeat` (`""`, `daily`, `weekdays`, `weekly`), `urgent` (critical urgency, for alarms). Due alerts become notifications for the app (category `x-tessera.alert`, action "Open" -> `AppModel.launchWithUrl(appId, uri)`). Kept in `<dataDir>/alerts.json` (in memory in mock/ephemeral runs); after a restart alerts missed by up to 12 h fire late ("missed, 07:00"), older ones are skipped. Limits: 64 per app, 512 in all. Does not wake the phone from suspend (needs an RTC wake alarm; Clock's systemd units remain the fallback). Example: `gdbus call --session -d org.tessera.Alerts -o /org/tessera/Alerts -m org.tessera.Alerts.Schedule org.tessera.Clock alarm-1 2026-06-05T07:00:00 "{'title': <'Alarm'>, 'repeat': <'weekdays'>, 'urgent': <true>}"` | `src/alertscheduler.*`, `Main.qml` | apps-productivity SHELL-1 |
| Status bar tap: `shell.scrollToTop()` springs the topmost shell list (Notification Center, else search results) to its top. Apps get nothing (no protocol). | `Main.qml` | overlays 3.8 |
| Client buffers: `ClientBuffers::configureEnvironment` sets `QT_WAYLAND_HARDWARE_INTEGRATION` before the compositor starts: `linux-dmabuf-v1` (Qt 6.12, needs no `EGL_WL_bind_wayland_display`, which Mesa 26 dropped), else `linux-dmabuf-unstable-v1`, plus `wayland-egl` when present. `wl_shm` stays available to every client. Skipped on the software renderer, offscreen, without a dmabuf plugin (desktop Qt), or when the variable (or `QT_WAYLAND_CLIENT_BUFFER_INTEGRATION`) is already set. Logged as "tessera: client buffers: ...". | `src/clientbuffers.*`, `main.cpp` | device W1 |
| Protocol versions: Qt creates `wl_seat` v4 and `wl_data_device_manager` v1; foot and other clients need v5 / v3 ("need interface version 5"). `ProtocolVersions` installs a global filter that raises both globals to v5 / v3 before the first client binds (checked against `wl_global_get_version`, left alone on any mismatch). `PointerFrames` sends the `wl_pointer.frame` that v5 clients wait for (Qt does not) after each pointer event batch. Clipboard copy/paste between clients works through Qt's data device (selection follows keyboard focus). `TESSERA_PROTOCOL_VERSIONS=0` disables. | `src/protocolversions.*`, `main.cpp` | device W2 |
| Keyboard focus: the seat's focus is logged as "tessera: keyboard focus window N" next to the model's "focus window" lines, so device logs show what clients get. A new or activated window gets `wl_keyboard.enter` (ctest `shell.nested_clipboard`). | `main.cpp` | device W3 |
| Hidden windows: `FrameThrottle` gives a surface with no visible view (hidden, transparent, off screen, screen off or lock screen over everything) a placeholder primary view, so it receives no frame callbacks and stops drawing; shown again it resumes. With `activated` this stands in for xdg_toplevel `suspended` (Qt's xdg_wm_base is v1, see core-request). `TESSERA_FRAME_THROTTLE=0` disables. | `src/framethrottle.*`, `main.cpp` | device W5/W6 |
| Apps out of sight: `AppSuspender` stops (SIGSTOP) apps that opted in with `X-Tessera-Suspend=true` 30 s after they left the screen (not active, or screen locked/off) and continues them when they are activated, launched again, asked to close, or the switcher opens; every 10 s with apps in the background it checks MemAvailable and below 12 % of RAM closes the least recently used background app (SIGKILL below half of that) and suspends the prewarmed host. `TESSERA_APP_FREEZE=0`, `TESSERA_APP_FREEZE_MS`, `TESSERA_APP_LOWMEM_KB`. | `src/appsuspender.*`, `main.cpp` | fast launch |
| First-party apps start from the prewarmed `tessera-apphost`: `main.cpp` enables core's `AppPrewarmer` when it is the compositor with real apps (`TESSERA_APP_PREWARM=0` turns it off). | `main.cpp`, `apps/kit/runner/README.md` | fast launch |
| Apps with a background process of their own (`X-Tessera-Prewarm=true`: the browser's web engine): started once with `Exec --background` 8 s after start (`AppModel.startBackgroundApps`, `TESSERA_APP_PREWARM=0` off, `TESSERA_APP_PREWARM_DELAY_MS`), and exempt from `ProcessReaper`, so closing the window keeps the process and the next launch is a window map. | `main.cpp` | apps/browser/README.md |
| Swipe-away ends the process: `ProcessReaper` watches `AppWindowModel`; when the last window of a pid is gone for 3 s it sends SIGTERM, then SIGKILL 3 s later. Checks the process start time first (no reused pid), cancels when the pid maps a window again, never touches the shell, pid 1 or exempt pids (xwayland-satellite). | `src/processreaper.*`, `main.cpp` | device W5 |
| X11 apps: `XWaylandSatellite` claims a free display `:N` at start (lock file, `/tmp/.X11-unix/XN` and the abstract socket) and starts `xwayland-satellite :N -listenfd ...` when the first X11 client connects; satellite maps X11 toplevels as xdg toplevels, so they are ordinary app windows. Exported as `TESSERA_X11_DISPLAY` and, on the device, as `DISPLAY` in the D-Bus/systemd activation environment (launcher starts need the core-request). Respawned on demand with back-off. Off in mock runs unless `TESSERA_XWAYLAND=1`; `TESSERA_XWAYLAND=0` turns it off, `TESSERA_XWAYLAND_SATELLITE=<path>` picks the binary. | `src/xwaylandsatellite.*`, `main.cpp` | device X11 |
| Desktop app windows: every toplevel is configured maximized to `Theme.appArea` by core (Kit apps: the whole screen, next row), whatever min size it asks for (ctest `shell.nested_desktop_min_size`), and `XdgDecorationManagerV1` asks for server-side decorations, which Tessera does not draw: no title bars. | `Compositor.qml` | desktop apps |
| Edge-to-edge Kit apps: `AppBus` exports `/org/tessera/Shell1` (`org.tessera.Shell1`) next to the launcher on the `org.tessera.Shell` name: `SafeArea(s appId) -> s` ("top,right,bottom,left" in client units for an `X-Tessera-App` app, "" otherwise), `SetStatusBarStyle(s style)` ("dark" / "light" / "" for the caller's windows, found by its pid); AppWindowModel sends `SafeAreaChanged(s)` from the same path when the insets change (keyboard). Apps the shell starts also get `TESSERA_SAFE_AREA`. Never in mock mode. Example: `gdbus call --session -d org.tessera.Shell -o /org/tessera/Shell1 -m org.tessera.Shell1.SafeArea org.tessera.Notes` | `src/appbus.*`, `Main.qml` | foundations 2.3 |
| Status bar over apps: while an app is at rest under the bar (no lock screen, NC, CC, search, switcher or call over it) `lightBackdrop` follows `AppWindowModel.activeBarStyle` (the Kit app's report, else the luminance of the client's sampled top edge); otherwise the `BackdropSampler` result. | `Main.qml` (`appUnderBar`, `barLight`) | overlays 3.4 |
| Idle rendering: an idle Home Screen, Lock Screen or app renders 0 frames (ctest `shell.tst_idleframes`). The shell holds the setup greeting and hidden analog clock springs still (workarounds, see core-requests; the clocks are found by `ItemSearch`, a C++ walk of the home screen's ~2500 items run on every app launch and close: 0.1 ms instead of 1.7 ms in JavaScript), and keeps one endless `PauseAnimation` running so that Qt never stops an animation driver that a pause phase already stopped (the "QUnifiedTimer::stopAnimationDriver: driver is not running" warning, seen in `appswitcher.gesture_arc-right` once the shell could go idle); a pause renders no frames. | `Main.qml` | device W6 |
| Boot order: in the compositor (`Main.deferSlots`, on when `Session.compositor`) Main creates only what the first frame shows: wallpaper, home indicator, app windows, status bar, and the lock screen (booted locked), home screen (unlocked) or setup assistant (not set up). The other slots are `LazySlot`s: once the first frame is swapped their QML files are compiled on Qt's loader thread and created asynchronously, one after the other in `Main.bootOrder` (home screen first, so an early unlock finds it, then the keyboard, since the setup assistant or the first app may focus a field within a second, then lock screen, power, Control Center, Notification Center, banners, call, OSD, search, setup; `Main.bootDelays` / `TESSERA_TEST_SLOT_DELAY=keyboard:3000` hold a slot back to reproduce a slow boot); `Main.bootComplete` / `bootSlotsLoaded()` mark the end. Asynchronous creation runs in 8 ms slices between events through the shell's own `IncubationController` (Qt's window controller rendered a frame per slice: 106 instead of 54 frames during boot). `StartupTrace` logs "tessera: startup: shell created at X ms, first frame at Y ms" and "... all slots ready at Z ms" (ms since exec). Tests and tessera-shot keep `deferSlots` off (every slot exists when Main is created). | `Main.qml`, `src/incubationcontroller.*`, `src/startuptrace.*`, `main.cpp` | startup |
| Test hooks: `--eval MS:JS` (repeatable) or `TESSERA_EVAL="MS:JS\|MS:JS"` runs JavaScript with `Tessera.Core` imported MS ms after start ("tessera: eval done: ...", MS times `TESSERA_TEST_TIMEOUT_SCALE`; the script's object stays alive, so objects it creates keep their bindings, e.g. the keyboard's `kb-probe.qml`); `TESSERA_REAP_GRACE_MS` shortens the reaper's grace. | `main.cpp` | tests |

## Render late (experiment P3, `developer.renderLate`, default off)

Goal: start each frame just before the vblank instead of right after the previous one, so touch
input that arrives during the interval is still in the frame (KWin and Mutter do this).
Code: `src/renderlate.*` (`FrameScheduler` = pure predictor, `RenderLate` = window hook),
wired in `main.cpp`. Tests: `tests/tst_renderlate.cpp` (ctest `shell.tst_renderlate`). Bench:
`tests/renderlate_bench.cpp` + `tests/renderlate-bench.sh`.

### How Qt's threaded loop works (and where the hook goes)

From `qtdeclarative/src/quick/scenegraph/qsgthreadedrenderloop.cpp` (Qt 6.12; read through a web
fetch, so function names are exact but the line numbers below are approximate, +-20):

- `maybeUpdate()` (~1125) / `postUpdateRequest()` (~800) end in `QWindow::requestUpdate()`. On
  eglfs that is delivered as `QEvent::UpdateRequest` to the `QQuickWindow` after a 5 ms GUI
  thread timer (`QT_QPA_UPDATE_IDLE_TIME`), and `QQuickWindow::event()` hands it to
  `handleUpdateRequest()` (~1100) -> `polishAndSync()` (~1265-1430). (That the event reaches
  the window's `event()` where a filter sees it is confirmed by the bench, not by reading Qt.)
- `polishAndSync()` on the GUI thread: flush frame-synchronous input events, `polishItems()`,
  emit `afterAnimating`, post the sync event to the render thread and block on its wait
  condition until the render thread has synchronised the scene graph; then advance the
  animations (the `QAnimationDriver` ticks here) and, if animations are running, post the next
  update request. Input arriving while the GUI thread waits is only seen by the next frame.
- Render thread, `QSGRenderThread::syncAndRender()` (~462-660): `beforeFrameBegin`, sync
  (GUI thread released after it), render, `afterRendering`, `rhi->endFrame()` (the swap; it blocks
  on the buffer queue, which with swap interval 1 on eglfs_kms ties it to the page flips),
  `frameSwapped`. The render thread only sleeps when no frame is pending
  (`processEventsAndWaitForMore()`, ~680); it has no explicit vsync wait of its own.
- Consequence: with continuous animation the next update request is posted right after the sync
  of the previous frame, i.e. while the previous frame is still rendering or waiting in its swap.
  Polish (and with it the input sampling) happens then, and the GUI thread blocks until the
  render thread comes out of the swap. Input sampled at polish time reaches the screen about
  two vblanks later on a double-buffered output.
- Hooks considered: `beforeFrameBegin` / a sleep on the render thread (too late: input is already
  sampled at polish, and the GUI thread is blocked, not reading input); a custom `QSGRenderLoop`
  (private API; `QSG_RENDER_LOOP` only picks built-in ones); `QQuickRenderControl` (our own loop,
  rewrites the compositor's rendering). What works with public API: an event filter on the
  `QQuickWindow` that holds back the `UpdateRequest` and re-sends it later. Input, timers and
  Wayland clients keep being served meanwhile; the frame then runs polish, sync and render in
  one go and ends just before the vblank.
- Animation clock: the animation driver is wall-clock, and `SpringValue` steps by the measured dt
  (`SpringTicker`, capped at 64 ms). A frame that starts later is sampled later and presented at
  the vblank, so steady-state motion is unchanged. The switch between immediate and late frames
  (after a miss, and at the calibration frames) shifts the sample time by up to about a frame, a
  small judder; calibration frames are therefore rare (every 180 frames).
- Not possible from outside Qt: knowing when the vblanks are. Qt exposes no flip timestamp
  (`frameSwapped` is when `eglSwapBuffers` returned). See the last section.

### What it does

`FrameScheduler` (times in ns, injected clock, unit tested with synthetic timings):

- Cost of a frame = GUI polish (filter pass-through to `afterAnimating`) + render thread time
  (`beforeFrameBegin` to `afterRendering`); the wait for the previous swap is not counted. The
  prediction is the 95th percentile of the last 32 frames, plus a margin (default 3 ms,
  `TESSERA_RENDER_LATE=<ms>`). CPU timings only: the GPU part of a frame is not seen (Qt has no
  GL ES timer query); the margin and the miss fallback cover it.
- Vblank estimate: a phase learned from "calibration" frames. Every 180 delayed frames, 4 frames
  start at once; the later ones block in the swap, and their swap time sits on a vblank (the swap
  time of a late frame does not: the buffer is free and the swap returns when the render ends).
  The period is refined from calibrations far apart (a refresh rate 0.1 % off drifts 1 ms/s).
- Plan for an update request: target = first vblank at or after `now + cost + margin` and after
  the vblank of the frame in flight; hold the request until `target - cost - margin` (up to two intervals: the request comes while the previous frame is still in flight and the new frame is shown one vblank after that one). No delay
  when `cost + margin` exceeds 90 % of a frame, before 8 frames of history, while the phase is
  unknown, or after more than 0.5 s idle (the first frame after idle starts at once; a single
  touch after idle gains nothing anyway).
- Miss (swap returned more than 1 ms after the target, or a skipped vblank in continuous
  rendering): the next 60 frames start at once (like Mutter and KWin falling back), and the
  margin grows by 1 ms (at most +4 ms), decaying by 20 us per clean late frame.
- Off: the event filter is not installed and the render-thread slots only test a flag; the
  default build behaves as before (`tst_renderlate::hookIsInertWhileOff`).

### Measured (host, simulated 60 Hz display)

The host has no vsync (Xvfb + llvmpipe) and no KMS, so real page flips cannot be measured here.
`tessera-renderlate-bench` runs the real Qt Quick threaded render loop with `RenderLate` and
simulates the display in the render thread (a `frameSwapped` handler sleeping until the vblank
the frame appears on; photon time = that vblank; two swap models, below). Mouse events are posted
with a steady-clock timestamp; latency = vblank of the frame whose sync saw the event minus the
injection time. Scenarios: `drag` = 123 Hz event stream during continuous rendering (age of the
newest event in each frame), `tap` = presses at random phase during continuous rendering,
`idle tap` = presses with nothing animating. Load: light = 1 ms sync + 3 ms render, heavy = 2 + 7
ms plus a 9 ms spike every 90 frames. The host was shared and busy (load average 18-40 on 32
cores, real-time scheduling not allowed), so wake-up jitter above the margin shows up as misses.
One 10 s run each: indicative, not precise.

Swap models: `blocking` = `eglSwapBuffers` returns at the vblank the frame is shown on (two
frames between sampling and photon in the baseline); `queued` = it returns when the render ends,
but not before the previous flip completed (legacy KMS with one flip queued; three frames in the
baseline). Which one the phone's eglfs_kms behaves like is not known until it is measured on the
device (roadmap P10).

| swap model, load | scenario | off: mean / p50 ms | on (3 ms): mean / p50 ms | missed vblanks off -> on |
|---|---|---|---|---|
| blocking, light | drag | 31.3 / 31.3 | 19.0 / 14.4 | 0 -> 3 of 497 |
| blocking, light | tap | 35.6 / 36.0 | 18.5 / 17.9 | 0 -> 1 of 498 |
| blocking, light | idle tap | 18.0 / 18.2 | 20.4 / 19.4 | - |
| blocking, heavy | drag | 30.7 / 30.3 | 27.0 / 28.7 | 6 -> 6 of ~480 (the spikes) |
| blocking, heavy | tap | 35.0 / 34.7 | 31.1 / 31.9 | 6 -> 6 |
| queued, light | drag | 48.0 / 48.0 | 34.5 / 30.2 | 0 -> 0 |
| queued, light | tap | 51.7 / 51.9 | 35.5 / 34.5 | 0 -> 0 |
| queued, heavy | drag | 46.9 / 46.9 | 45.6 / 46.2 | 0 -> 0 |
| queued, heavy | tap | 50.6 / 50.0 | 47.3 / 47.8 | 0 -> 0 |
| queued, either | idle tap | 18-22 | 18-22 | no change |

An earlier run with margins 2 and 4 ms: blocking, light drag 31.3 -> 15.9 (2 ms) / 16.0 (4 ms),
tap 35.4 -> 20.3 / 23.1; queued, light drag 47.2 -> 41.2 / 39.5.

Reading it:

- Light shell (4-5 ms of work per frame): 12-17 ms less latency while rendering continuously (the
  roadmap guessed 8-10); about one interval minus cost minus margin. The p50 improves more than
  the mean because the frames after a calibration or a fallback start at once.
- Heavy shell (9+ ms with spikes): the 95th percentile of the cost often exceeds what fits, so
  only part of the frames is delayed, the gain shrinks to 1-4 ms, and misses are not reduced
  (spikes are unpredictable; the scheduler only limits the damage by falling back). Apart from
  host-jitter misses (0.2-0.6 % of the frames in the light runs) delaying did not make frames miss
  that would not have missed anyway.
- Idle taps (one event, nothing animating): no gain, as expected; the frame already starts at once
  and is shown at the next vblank. Render late helps streams (drag, fling, scroll) and
  animations under input, not a single tap after idle.
- Phone caveat: the predictor sees CPU time only. The Adreno's part of a frame is not in the
  number; if the swap blocks until the previous flip, GPU overruns show up as misses and trigger
  the fallback, but a GPU-heavy screen (blur) may then fall back most of the time.

### Try it

On the host (nested): `TESSERA_RENDER_LATE=3 scripts/run-dev.sh`. `QT_LOGGING_RULES="tessera.renderlate.debug=true"`
prints every plan and every miss with its reason. On the phone: `TESSERA_RENDER_LATE=3` in the
session environment, or `"developer.renderLate": true` in `~/.config/tessera/settings.json`
(live, default margin); compare dropped frames in the performance overlay / `perf.log` and how a
drag trails the finger, with and without. Margins 2-5 ms are worth trying; a miss every few
seconds in the debug log means the GPU part is not covered and render late does not suit that
screen yet. The bench: `shell/tests/renderlate-bench.sh build 10` (needs Xvfb).

### What a Qt patch or a DRM source would give

- The vblank phase without calibration frames: the flip event time. eglfs_kms knows it per flip
  (`QEglFSKmsGbmScreen` page flip handler); Qt does not expose it. Without patching Qt: a
  non-master `drmCrtcGetSequence()` on the card returns the last vblank time (not tried; no KMS on
  the host).
- GPU time per frame (a fence-based or Vulkan timestamp measure; Qt's GL ES path has none).
- Moving the wait into the loop (`QSGThreadedRenderLoop` could delay `postUpdateRequest()` itself)
  and making `requestUpdate()` follow the vblank instead of a 5 ms timer.

## Tests and screenshots

- `tests/tst_shell.qml` (slots, wake, idle inhibit, calls, status bar backdrop, app style and tap, SMS notifications)
- `tests/tst_bootorder.qml` (deferred boot: only the lock screen / home screen / setup and the always-on slots exist before the first frame, the rest load afterwards in `bootOrder`, disabled slots are skipped, late slots work, the keyboard comes right after the home screen, `bootDelays` holds a slot back)
- `shell.nested_client` also expects the launch trace of core's AppWindowModel: for each process the shell
  started, `tessera: window <id> of pid <pid>: toplevel after <ms> ms, first frame after <ms> ms` (process
  start to xdg_toplevel and to the first buffer). Read it in the device log to see what tap-to-app costs.
- `tests/startup_budget.sh` (ctest `shell.startup_budget`: a real `tessera` boot reports its first frame before "all slots ready", within generous budgets)
- `tests/tst_shellparts.cpp` (pure C++ helpers: luminance compositing, phone numbers, vCards, launcher URI checks and MIME candidates)
- `tests/tst_alerts.cpp` (alert occurrences incl. weekdays, refusals and limits, delivery as notifications and tap to open, repeats, persistence and missed alerts after a restart)
- `tests/tst_launcher_dbus.cpp` (`org.tessera.Launcher`, `org.tessera.Alerts` and `org.tessera.Shell1` (safe area, status bar style by pid, `SafeAreaChanged`) round trips on a private dbus-daemon; skipped without `dbus-daemon`)
- `tests/tst_renderlate.cpp` (render late: percentile predictor, vblank phase from calibration frames for blocking and queued swaps incl. a 0.08 % drifting refresh rate, fallback after a miss and recovery, no delay when a frame does not fit or after idle, the window hook holds exactly one update request and is inert while off)
- `tests/tst_idleframes.cpp` (frames rendered by an idle Home Screen, Lock Screen and app: must be 0 over 2 s; clock ticks at most one frame each)
- `tests/tst_compositorparts.cpp` (client buffer choice, wl_global version raise on a real wl_display, process reaper incl. reused pids and exemptions, X11 display claim and on-demand spawn with a fake satellite, on-screen test of the frame throttle)
- nested compositor ctests (`shell.nested_*`, see CMakeLists.txt); `tests/shellclient.c` (`tessera-shellclient`) is a raw client binding wl_seat v5 / wl_data_device_manager v3 for `nested_clipboard` (focus + copy/paste between two clients), `nested_hidden_frames` (no frame callbacks while hidden, activated state), `nested_reap` (swipe-away of a client that closes its window but keeps running and ignores SIGTERM) and `nested_desktop_min_size`
- `screens/appearance-crossfade-mid.png`: Control Center, 100 ms after a tap on the
  appearance tile (GL): the light frame still shows through the dark one.
  `build/bin/tessera-shot --backend xvfb --state '{"locked":false,"setupComplete":true,"ccOpen":true}' --script '[{"wait":600},{"tap":[60,370]},{"wait":100},{"shot":"shell/screens/appearance-crossfade-mid.png"},{"wait":700},{"expect":{"darkMode":true,"appVisible":false}}]' --out /tmp/after.png`
- `screens/app-kit-edge-to-edge.png`, `app-kit-edge-to-edge-dark.png` (Messages, dark),
  `app-kit-light-bar.png` (Camera, light content), `app-other-client-strip.png`
  (tessera-testclient in the app area, strip in its sampled teal): a real (not mock)
  nested shell at the FP4 scale on a private session bus, 1081 px scaled to 786.
  `dbus-run-session -- xvfb-run -a -s "-screen 0 1280x1024x24 +extension GLX" env QT_QPA_PLATFORM=xcb
  QT_SCALE_FACTOR=2.75 XDG_DATA_DIRS=build/share:/usr/share XDG_CONFIG_HOME=<dir with
  tessera/shell.conf: setupComplete=true> build/bin/tessera --unlocked --exec build/bin/tessera-app-notes
  --screenshot out.png --screenshot-delay 4000 --quit-after-screenshot` (TESSERA_MOCK unset; status
  icons are empty without real services)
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
