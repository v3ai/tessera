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
- Status: open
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
