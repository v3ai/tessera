# Core requests: lockscreen

## Unlock wallpaper zoom keyed on `locked`
- Status: open
- Need: the wallpaper's unlock zoom is `locked ? 0.1 * (1 - lockProgress) : 0`. That forces the lock screen to keep `locked == true` until its layer has left (about 0.3 s after the release), so other modules see `locked` flip slightly late.
- Why: unlocking should be visible to everyone at the moment of the decision (apps, power timers) while the zoom still animates.
- Proposed API: wallpaper zooms on `lockProgress < 1` regardless of `locked`, or ShellState gets `unlocking` (bool, writer lockscreen).
- Workaround meanwhile: `locked` turns false when the layer has left; `lockProgress` runs 0 -> 1 during the exit.

## Pending launch after unlock (notifications, camera)
- Status: adopted. The lock screen launches `ShellState.pendingLaunchAppId` after a successful unlock (through
  `ShellState.beginLaunch`) and then runs `NotificationStore.runPending()`; cancelling clears both. The camera button uses the
  same property (the private `pendingAppId` is gone).

## Flashlight backend and camera app
- Status: open
- Need: `Flashlight` real backend (services); the camera button launches the first app matching "camera" in `AppModel`.
- Workaround meanwhile: mock only.

## Setting the passcode
- Status: done (setup changes the account password through services' PasscodeAuth, task SU-1; Settings ST-1)
- Need: a settings UI (setup assistant or a settings app) to enable `LockAuth.passcodeSet`; today it is the `[lock] passcode=true` key in `lockscreen.conf`.
- Workaround meanwhile: edit the file; PAM service `tessera` must exist (see modules/lockscreen/README.md).

## Core status (core/requests wave)

- Unlock wallpaper zoom keyed on `locked`: **deferred.** Wallpaper can already derive the zoom from `lockProgress < 1`; adding `unlocking` needs wallpaper and lockscreen to change together, so it is left to those owners (no core change required).
- Pending launch after unlock: **done.** `ShellState.pendingLaunchAppId` (string). Notifications set it and ask to unlock; the lock screen launches it after a successful unlock and clears it (also clears it when the unlock is cancelled). `ShellState.reset()` clears it. The modules' README `Writes:` lines must list it when they adopt it.
- Flashlight backend: **declined for core** (services).
- Setting the passcode: **done in core.** New `Passcode` singleton (see setup.md). A settings UI is still needed to call `Passcode.set()` after setup.

## EdgeSwipeArea axis lock (spec lockscreen.md 2.4, task CORE-1)
- Status: open
- Need: `EdgeSwipeArea.axisLock` (default true for vertical edges): when the first 6 pt of motion are outside the 1.2 cone the
  area does not activate (or gives its grab up) so a sideways DragHandler under it gets the drag.
- Why: the unlock areas take the grab with `CanTakeOverFromAnything` even for sideways drags (side swipes on the lock screen,
  P2) and then only ignore the motion.
- Workaround meanwhile: the unlock areas no longer cover the notification list (bottom zone + empty wallpaper above the list),
  and a drag whose start is mostly sideways (|lateral| > 1.2 |distance|) never lifts the layer.

## Lock clock size and layout grid (spec lockscreen.md 3.1)
- Status: open
- Need: `Theme.lockClock` at 108 pt (today 96 pt), plus layout tokens for the lock grid if other modules (cover sheet,
  always-on) should share them: date line top 76, clock cap top 98, content list bottom `screenHeight - 128`.
- Why: the spec's grid; the lock screen keeps a local `clockFont` (108 pt, same family/weight/tracking as `Theme.lockClock`).
- Workaround meanwhile: local `LockScreen.clockFont`, `dateTop`, `clockTop`, `clockBottom`, `listBottom`.

## ShellState.ncShown and the cover sheet (spec lockscreen.md 11.1, task CORE-2)
- Status: open
- Need: `ShellState.ncShown` (real 0..1, written by notifications) for the position of the cover sheet; the lock screen would
  draw the sheet (`locked || ncShown > 0`, `y = -(1 - ncShown) * height` while unlocked) and NotificationCenter stops drawing its
  own (`drawsSheet: false`).
- Why: one surface for the lock screen and the Notification Center (same clock, list, controls).
- Workaround meanwhile: NotificationCenter keeps drawing its own sheet; the shared list component (`LockScreenNotifications`)
  already carries the history header, so both look alike. `test_coverSheetFollowsNcShown` waits for this.

## Settings keys (docs/SETTINGS-KEYS.md)
- Status: open
- Need: document `notifications.lockDisplay` ("count" | "stack" | "list", default "stack", read by the lock screen) and
  `sound.keyboardHaptics` (bool, default false: passcode key ticks).
- Workaround meanwhile: read with defaults through `SettingsStore`.

## Emergency dialer
- Status: open
- Need: a way to start an emergency call screen from the lock screen (services/telephony or a dialer app with an
  "emergency" entry point).
- Why: the passcode pad's bottom row has an Emergency button (4.3); it stays hidden (`PasscodePad.emergencyAvailable`) until
  something can handle it.

## Media mock transport and output picker (spec lockscreen.md 3.6)
- Status: open
- Need (services): the mock `Media.next()` / `previous()` change to another mock track (today they do nothing in mock
  mode), and an output list (`Media.outputs`, `Media.setOutput(id)`) for the "Play on" button.
- Why: the now playing platter has previous / next and an output button; in mock mode they have no visible effect.
- Workaround meanwhile: the platter emits `transportInvoked(action)` / `outputRequested()`; the output button does nothing else.


## ShellState.lockAuthenticated (biometrics spec 7.4, task CO-1)
- Status: done (core property; the lock screen binds it and lists it on its Writes: line)
- Need: `ShellState.lockAuthenticated` (bool, written by lockscreen: true while locked and face-matched, false
  on screen off / unlock), then add it to the lockscreen README `Writes:` line.
- Why: notifications reveals "When Unlocked" previews after a match without depending on the lock screen.
- Workaround meanwhile: the lock screen binds `NotificationStore.lockAuthenticated` to `LockFace.matched && locked`.
  `NotificationStore` already follows `ShellState.lockAuthenticated` by name once it exists, so the switch needs no
  notifications change; the lock screen then writes ShellState instead.

## PAM `nodelay` for the lock screen service (biometrics spec 4.2, task PK-1)
- Status: done (packaging/pam.d/tessera)
- Need: `packaging/pam.d/tessera` auth line `auth required pam_unix.so nodelay`, with the comment
  `# nodelay: Tessera applies its own escalating delays (docs/specs/biometrics.md 4.6).`
- Why: pam_unix sleeps about 2 s after a wrong password; together with the shell's own 1 min .. 1 h delays a wrong
  code feels hung. `LockAuth` also sets a no-op `PAM_FAIL_DELAY` callback (guarded by `#ifdef PAM_FAIL_DELAY`),
  which covers Linux-PAM, but the service file should say it too.

## services' FaceAuth / PasscodeAuth (biometrics spec 3.5, 3.6)
- Status: info for the services owner / architect
- `LockAuth` and `LockFace` look up `Tessera.Services/PasscodeAuth` and `Tessera.Services/FaceAuth` with
  `QQmlEngine::singletonInstance` when the engine creates them and forward everything (no link dependency, nothing
  to wire). Names they rely on: FaceAuth `state` (enum keys `FaceIdle` .. `FaceError`), `scanning`, `matched`,
  `allowed`, `requireReason`, `failedAttempts`, `openOnMatch`, `requireBlink`, `scan(reason)`, `cancel()`,
  `requirePasscode(reason)`, `notePasscodeUnlock()`, `noteUnlock(method)`, signal `scanFinished(result)`;
  PasscodeAuth as spec 3.6 (`verify` -> `verified`, `learnFormat`, `reset`, `kind`, `digits`, `formatKnown`,
  `busy`, `failedAttempts`, `lockedOut`, `lockoutRemaining`).
- Until then the built-in fallbacks (PAM / legacy record / mock for passcodes, a fake for face) keep the lock
  screen, power and setup working; the fake also registers itself as Registry `"FaceAuth"`.

## Adaptive `Theme.onWallpaper` (light wallpapers)

See docs/core-requests/homescreen.md: the lock screen derives `ink` / `inkSecondary` from its own
wallpaper's `lightArt` and drops the dark legibility scrims on light art. It can use the core token
once it exists.
