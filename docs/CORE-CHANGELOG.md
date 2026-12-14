# Core changelog

Changes to `modules/core`, `shell/` and `cmake/` that modules may adopt. Each
request's outcome is recorded in `docs/core-requests/<module>.md` under
"Core status".

## icon packs (core, settings)

- `AppIcon.pack` (default `LiveSettings.iconPack`, key `homescreen.iconPack`): the installed pack's picture of an
  app replaces its icon wherever `AppIcon` draws it. Nothing to adopt. docs/ICON-PACKS.md.

## Qt 6.12.1: JavaScript runs in the interpreter (core/qt-6.12.1-jit)

- `modules/core/src/qtquirks.h`, `tessera::applyQtQuirks()`: called by the shell, tessera-qmltest
  and tessera-shot before their QML engine (the Kit app host has the same rule). On Qt 6.12.1
  exactly (the library loaded at run time) it sets `QV4_FORCE_INTERPRETER=1`: that release's V4
  JIT miscompiles hot JS functions (lock screen swipe, OSD toast text, wallpaper tilt broke on
  Alpine edge; all pass with the interpreter and on 6.12.0). Nothing changes on other versions.
  Drop the rule once the distributions ship a fixed Qt.

## home pager: App Library backdrop follows the finger (homescreen/pager-catch)

- `ShellState.appLibraryShown` (real, W: homescreen): how much of the App Library the home pager
  shows, 0..1, continuous while swiping; -1 (the default and after `reset()`) when no home screen
  reports it. The wallpaper's App Library dim and blur follow it 1:1 (as the Today side and the
  search pull already do) instead of springing on `appLibraryOpen` after the release; without a
  report, `appLibraryOpen` still decides.

## app launch: spawn without copying the shell (perf/app-launch)

Details: `docs/APP-LAUNCH.md`.

- `AppModel::startCommand()` and `AppPrewarmer` start processes with vfork semantics
  (`QProcess::UnixProcessFlag::UseVFork`; the prewarmer also `CreateNewSession`) instead of a
  fork of the compositor: the shell's GUI thread is held 0.3-0.9 ms per launch / host start
  instead of 8-17 ms (desktop host). Same pid, session, stdin, oom_score_adj and journal
  handling. `TESSERA_LAUNCH_VFORK=0` restores fork.
- The launch latency on the log ("first frame after N ms") now counts from before the process
  start, so it includes it. Debug lines on `tessera.launch` give each launch's and host start's
  GUI-thread cost (`QT_LOGGING_RULES=tessera.launch.debug=true`).

## fast app launch (apps/fast-launch)

Details: `apps/kit/runner/README.md` (the host), `modules/core/src/appprewarmer.h`,
`shell/src/appsuspender.h`, `modules/core/src/launchsnapshots.h`.

- **Prewarmed app host.** First-party apps start from an idle `tessera-apphost` process instead
  of a fresh exec when their `.desktop` file names the module (`X-Tessera-Module=TesseraApp.Notes`,
  written by `tessera_add_app`; `NO_PREWARM` and Qt WebEngine apps leave it out). New:
  `AppPrewarmer` (C++ singleton: `enabled`, `ready`, `launch(message)`, `setSuspended()`),
  `DesktopEntry.tesseraModule`, `AppModel::hostMessage()`, `hostEnvironment()`,
  `appHostProgram()`, `setHostInTests()`. `AppModel.launch()` and friends are unchanged for
  callers; the log line says `(prewarmed host)`. Env: `TESSERA_APP_PREWARM=0`,
  `TESSERA_APP_PREWARM_DELAY_MS`, `TESSERA_APPHOST`.
- **Apps out of sight.** `AppSuspender` (shell): apps with `X-Tessera-Suspend=true`
  (`tessera_add_app(... SUSPEND_IN_BACKGROUND)`, `DesktopEntry.suspendable`) are stopped 30 s
  after they left the screen and continued when shown, launched again, closed, or when the
  switcher opens. Under memory pressure the least recently used background app is closed and
  the idle host is given up. New signal `AppWindowModel.closeRequested(windowId)`. Env:
  `TESSERA_APP_FREEZE=0`, `TESSERA_APP_FREEZE_MS`, `TESSERA_APP_LOWMEM_KB`.
- **Launch snapshots.** `LaunchSnapshots` (QML singleton in Tessera.Core: `source(appId, dark)`,
  `has()`, `capture(item, appId, dark)`, `remove()`, `clear()`, `enabled`, `revision`): the app
  switcher stores a picture of an app's first screen after a cold start and its splash shows it
  at the next one. `TESSERA_LAUNCH_SNAPSHOTS=0` turns it off.
- Other `.desktop` keys of first-party apps stay independent of these (each feature reads only
  its own `X-Tessera-*` key), so further keys can be added without touching this code.

## edge-to-edge apps (fix/fullscreen-apps)

Details in ARCHITECTURE.md ("App windows") and foundations spec 2.3.

- Every app window rests in a full-screen frame. Kit apps (`X-Tessera-App=true`) are configured to
  the whole screen and get safe-area insets (`TESSERA_SAFE_AREA`, D-Bus `org.tessera.Shell1` on
  `/org/tessera/Shell1`: `SafeArea(s)`, `SetStatusBarStyle(s)`, signal `SafeAreaChanged(s)`); other
  clients keep the app area with a strip in their sampled top colour above them.
- New: `AppWindowModel.safeArea` (W: appswitcher), `activeBarStyle`, roles `edgeToEdge`,
  `topColor`, `barStyle`, `setTopColor()`, `setStatusBarStyle(pid, style)`,
  `setWindowStatusBarStyle()`, `safeAreaInsets()`, `safeAreaInsetsFor(appId)`;
  `AppModel.isEdgeToEdge()`; `DesktopEntry.tesseraApp`; `EdgeColorSampler`; `AppSurfaceView.frame`
  / `sampleTopEdge` / `contentTop`.
- Behaviour: `AppWindowLayer` window views are screen sized (`appWindowView`); switcher cards and
  zooms use the screen size; the status bar takes the app's style over an app at rest.
  Mock windows of first-party Kit apps are edge to edge too (bash, maps, mail, ... are not).

## foundations, motion and requests wave (impl/core)

Adopt at will; nothing was renamed or removed. Details in `modules/core/README.md`.

**Behaviour changes modules should check**

- `Theme.safeArea.bottom` is 34 (was the home-indicator height); home grid metrics follow the
  reference grid (60 pt icons, 90 x 98 pt pitch, `Theme.grid.columnX/rowY/widgetRect`).
- Text styles read the 12-step text-size table; titles are their emphasized form. Body at the
  largest non-accessibility step is 23 pt.
- Reduce motion: durations are no longer shortened (`Motion.timeScale` only follows
  `Session.instantAnimations`); springs clamp their damping to >= 1 instead. **Tests that set
  `ShellState.reduceMotion` to make animations finish fast must switch to
  `Session.instantAnimations = true`** (reset it in cleanup).
- `Haptics` drops selections within 35 ms of the previous haptic and same-style impacts within
  50 ms, except in mock mode (tests still count every request). Error notifications are 4 pulses;
  `long-press` is the medium impact.
- `AppIcon.pressed` darkens instead of fading to 0.55 opacity.
- `Material` with radius >= 12 draws continuous corners.
- Full-height `EdgeSwipeArea`s (thicker than the edge strips) now have `axisLock` on: horizontal
  drags go to items underneath. Set `axisLock: false` to keep the old behaviour.
- `ContinuousRect` is now a core type (same name as the widgets module's local file, which it
  replaces wherever it resolves first; it accepts `fillColor/strokeColor/strokeWidth` too).

**New API**

- Theme: text-size table (`textStep`, `textStyle()`, `scaled()`, `leading.*`), `weight()`,
  `tracking()`, `fixed.*`, `tabularFeatures`, full semantic colour set with IC values,
  `elevated.*`, `bg()`, `accent` choice, `dim.*`, `shadow.*`, `vibrant*`, material `solid` /
  `darkStyle`, `radius.concentric/capsule/groupedCard/alert/menu`, `hairline`, `pixelAlign()`,
  grid/folder/cc/keyboard tokens, `increaseContrast`, `reduceTransparency`.
- `Elevation` attached property; `ContinuousRect`; `VelocityTracker`; `ScrollPhysics`;
  `Glass` (regular / clear / tinted, press scale spring and glow, RT and software fallbacks;
  no lens edge or backdrop-adaptive style yet), `Theme.glass.*`.
- Motion presets `push page bounceBack momentum fade keyboard ccExpand ccPress sliderRelease press
  thumb lens popIn popOut`, `reducedPreset()`, `effective()`, `decelerationNormal/Fast`.
- `Session.instantAnimations`, `Session.inputMethodProblem()`.
- `SpringValue.effectiveDampingFraction`; tracked release velocity with the 80 ms rest rule.
- `EdgeSwipeArea.axisLock/axisCone`.
- `Haptics.pattern()`, `rateLimited`, `droppedCount`, `resetRateLimit()`.
- `AppModel` `actions` role, `actions()`, `launchAction()`, `actionLaunched`; child env
  `TESSERA_SHELL_CALL_UI=1`.
- `AppWindowModel.requestScrollToTop()`, `scrollToTopRequested(appId)`, bus signal
  `org.tessera.Shell1.ScrollToTop(s)`.
- `ShellState.ncShown` (W: notifications), `homePosition` (W: homescreen),
  `homePressedWhileHome()`; `activeGesture` may be held by homescreen ("homedrag");
  `powerMenuOpen` may be opened by controlcenter.
- `LiveSettings`: `textStep`, `largerText`, `increaseContrast`, `buttonShapes`, `onOffLabels`,
  `differentiateWithoutColor`, `accent`, `iconStyle`, `iconTintHue`, nine keyboard keys,
  `notificationPreviewsMode`, `notificationLockDisplay`, `lockAccessories`.
- `Icon` renders Qt resource paths; unknown names draw a placeholder.
- Device profile `volumeKeysCenterY` (FP4 235, estimate).

Open items for other owners are in `docs/core-requests/core.md`.

## live settings fixes

- `Session.timeoutScale` (from `TESSERA_TEST_TIMEOUT_SCALE`, default 1): tests multiply their waits by it.
- `ShellState`: writing `darkMode` directly keeps `appearanceMode` at light/dark (not while "auto"); values
  read from `shell.conf` are no longer written back.
- `LiveSettings`: only a change of the Focus schedule keys re-evaluates the schedule, not the call options.

## core/requests wave

New C++ singletons (Tessera.Core, all with tests in `modules/core/tests/tst_corerequests.cpp`):

- `SettingsStore`: shared key/value store over `~/.config/tessera/settings.json`
  (dotted keys, atomic write, mode 0600, other keys preserved, memory only
  under `Session.ephemeral`). Use `<module>.<name>` keys.
- `Passcode`: the device passcode. `set / verify / clear / isSet / length`,
  back-off (`failedAttempts`, `lockedUntil`, `retryAfter`). Same stored format
  as the setup assistant's.
- `Badges`: unread counts per app (`counts`, `count(appId)`, `set`, `setAll`,
  `total`). Producer: notifications. Readers: home screen, app library.
- `SettingsLinks`: the `tessera-settings:<panel>` deep-link scheme
  (`open`, `panelOf`, `url`, `panels`, `panelRequested`).

Extended:

- `AppModel`: roles `addedAt`, `lastLaunched`, `launchCount`; invokables
  `launchCount`, `lastLaunched`, `recentApps`, `clearUsage`; signal
  `launchCountChanged`. Usage is persisted in `SettingsStore` key `usage`.
- `ShellState`: `launchSerial` (bumped by every launch-origin write),
  `pendingLaunchAppId`, `callActive` (written by the shell),
  `appearanceMode` (light / dark / auto, persisted, day/night schedule),
  `requestWake(reason)` + `wakeRequested(reason)`, `homeRequested()`;
  `goHome()` with no app in front now resets `homePage` to 0.
- `Session.locale` (writable, applies `QLocale`, persisted), `restoreLocale()`;
  `Clock.use24h` follows. Device profile field `volumeKeysSide`.
- `Theme`: `grid.{cellGap, cellWidth, top, rowHeight, dockHeight, dockInset,
  edgeZone}`, `folder.*`, `badge.*`, `veil.*` (notification cards and pills),
  `call.*`, `nightShiftTint`.

Shell (`shell/Main.qml`):

- New slot `call` (z 55): `CallOverlay` above the lock screen and every panel,
  below the status bar. Hidden while power's compact incoming-call banner is up.
  `PowerLayer` only instantiates its own overlay when there is no `slot.call`.
- `ShellState.callActive` bound to `Telephony.callState`.
- `wakeRequested` -> `PowerController.wakeForEvent()`; notification banners
  while locked/blanked and incoming calls request a wake.
- The home key is ignored while the screen is off.
- Night shift: warm full-screen tint (`nightShift`, z 105) while `Display.nightShift`.
- `main.cpp` restores the saved locale at startup.

## live settings

The Settings app's keys take effect in the running shell (table: `docs/SETTINGS-KEYS.md`):

- `ShellState` watches `shell.conf` (`setConfigFile(path)`, `reloadPersisted()`): external edits of `darkMode`,
  `appearanceMode`, `doNotDisturb`, `rotationLocked`, `lowPowerMode`, `reduceMotion` are merged live, and a property
  writes only its own key, so nothing Settings wrote is reverted.
- `LiveSettings` (new singleton, created for every engine that imports Tessera.Core): typed view of `settings.json`
  (`hapticsEnabled`, `textScale`, `boldText`, `reduceTransparency`, `autoLockSeconds`, `use24hOverride`, `focus*`,
  `home*`, `notificationPrefs(appId)`, ...). Applies `sound.haptics` -> `Haptics.enabled`, `locale` -> `Session.locale` and
  the Focus schedule -> `ShellState.doNotDisturb` itself.
- `Theme` fonts scale with the text size and gain bold text; `Clock.use24h` honours `datetime.use24h`; `Material` falls back
  to opaque tints with Reduce Transparency; `AppModel` follows an external reset of `usage`.
- `ExternalSettings` (test bench singleton): plays the Settings app in tests (`begin()`, `writeJson`, `writeShellConf`, `end()`).
- Consumers adopted: wallpaper (store keys), power (auto-lock), notifications (per-app prefs, previews), home screen
  (labels, badges, new apps), search (suggestions), lock screen (shared passcode record), keyboard (clicks flag).
- Kit: `KitSettings` also watches `settings.json` (text size, bold text, haptics); `KitTheme`/`KitHaptics` follow.

## Glass without offscreen passes (core/prerender-perf)

- `Material` over a wallpaper (`shared`) samples the shared blurred copy directly (shader `materialpatch`, now with a
  `dim` uniform) instead of copying its rect into a texture of its own and masking that: moving glass (paging, jiggle,
  folder zoom, the unlock swipe) and dimming the wallpaper cost no offscreen pass. `shared` also covers sources that
  offer `backdropSource` + `backdropDim` (the lock wallpaper).
- `Material.live: false` + `refresh()`; `Backdrops.underlayUsers`.
- `tessera` logs `tessera: renderer: <GL_RENDERER>, <GL_VERSION>, render loop ..., swap interval ...` once and warns
  when a device session is drawn by a CPU rasteriser.
- ctest `shot.glass_gl` checks these on the GL path.

## Background processes of apps (browser/fast)

- Desktop key `X-Tessera-Prewarm=true` (`DesktopEntry::prewarm`): the app keeps a process without a window.
  `AppModel.keepsBackgroundProcess(appId)`, `AppModel.startBackgroundApps()` (`Exec --background`, not a launch).
- `tessera` starts them once `TESSERA_APP_PREWARM_DELAY_MS` (8 s) after start (`TESSERA_APP_PREWARM=0`: off) and
  `ProcessReaper` leaves their processes alone when the last window closes. Used by the browser's web engine
  (apps/browser/README.md, "Fast launch"; docs/core-requests/kit-browser.md, 0).

## Open gaps (not done)

Idle inhibitors (Qt exposes no inhibitor API), UI rotation and output rotation,
stop rendering while the screen is off, low-power frame cap, rounded client
clipping, content-aware home indicator / status bar luminance, desktop actions,
`xdg_activation_v1`, a dedicated top-most blank slot, the platform keyboard
plugin warning, packaging dependencies, and everything marked "declined for
core" (services and module-owned APIs).
