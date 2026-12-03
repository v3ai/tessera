# Core changelog

Changes to `modules/core`, `shell/` and `cmake/` that modules may adopt. Each
request's outcome is recorded in `docs/core-requests/<module>.md` under
"Core status".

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

## Open gaps (not done)

Idle inhibitors (Qt exposes no inhibitor API), UI rotation and output rotation,
stop rendering while the screen is off, low-power frame cap, rounded client
clipping, content-aware home indicator / status bar luminance, desktop actions,
`xdg_activation_v1`, a dedicated top-most blank slot, the platform keyboard
plugin warning, packaging dependencies, and everything marked "declined for
core" (services and module-owned APIs).
