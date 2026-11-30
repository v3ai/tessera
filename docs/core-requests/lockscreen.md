# Core requests: lockscreen

## Unlock wallpaper zoom keyed on `locked`
- Status: open
- Need: the wallpaper's unlock zoom is `locked ? 0.1 * (1 - lockProgress) : 0`. That forces the lock screen to keep `locked == true` until its layer has left (about 0.3 s after the release), so other modules see `locked` flip slightly late.
- Why: unlocking should be visible to everyone at the moment of the decision (apps, power timers) while the zoom still animates.
- Proposed API: wallpaper zooms on `lockProgress < 1` regardless of `locked`, or ShellState gets `unlocking` (bool, writer lockscreen).
- Workaround meanwhile: `locked` turns false when the layer has left; `lockProgress` runs 0 -> 1 during the exit.

## Pending launch after unlock (notifications, camera)
- Status: open
- Need: shared `ShellState.pendingLaunchAppId` (see docs/core-requests/notifications.md). The lock screen already does this privately for its camera button (`pendingAppId`).
- Workaround meanwhile: tapping a notification on the lock screen still does nothing. The camera button now prefers an exact camera appId/name over the first search hit.
- Priority: high.

## Flashlight backend and camera app
- Status: open
- Need: `Flashlight` real backend (services); the camera button launches the first app matching "camera" in `AppModel`.
- Workaround meanwhile: mock only.

## Setting the passcode
- Status: open
- Need: a settings UI (setup assistant or a settings app) to enable `LockAuth.passcodeSet`; today it is the `[lock] passcode=true` key in `lockscreen.conf`.
- Workaround meanwhile: edit the file; PAM service `tessera` must exist (see modules/lockscreen/README.md).
