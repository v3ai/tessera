# Core changelog

Changes to `modules/core`, `shell/` and `cmake/` that modules may adopt. Each
request's outcome is recorded in `docs/core-requests/<module>.md` under
"Core status".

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

## Open gaps (not done)

Idle inhibitors (Qt exposes no inhibitor API), UI rotation and output rotation,
stop rendering while the screen is off, low-power frame cap, rounded client
clipping, content-aware home indicator / status bar luminance, desktop actions,
`xdg_activation_v1`, a dedicated top-most blank slot, the platform keyboard
plugin warning, packaging dependencies, and everything marked "declined for
core" (services and module-owned APIs).
