# Core changelog

Changes to `modules/core`, `shell/` and `cmake/` that modules may adopt. Each
request's outcome is recorded in `docs/core-requests/<module>.md` under
"Core status".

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

## Open gaps (not done)

Idle inhibitors (Qt exposes no inhibitor API), UI rotation and output rotation,
stop rendering while the screen is off, low-power frame cap, rounded client
clipping, content-aware home indicator / status bar luminance, desktop actions,
`xdg_activation_v1`, a dedicated top-most blank slot, the platform keyboard
plugin warning, packaging dependencies, and everything marked "declined for
core" (services and module-owned APIs).
