# Core requests from appswitcher

## Consume-once launch origin
- Status: open
- Need: a way to know that `ShellState.launchOrigin` belongs to the launch that is happening now.
- Why: the launch zoom starts at the icon rect. `launchOrigin` / `launchingAppId` stay set after the
  window appeared, so a later launch of the same app from search or a notification would zoom from
  the old icon rect (and the same rect written twice emits no change signal).
- Proposed API: `AppWindowModel` (or `ShellState`) clears `launchOrigin` and `launchingAppId` when the
  window of that app becomes active (`activeChanged` with a matching appId), or `ShellState.launchSerial`
  (int, incremented by every launcher write) so readers can tell a fresh request from a stale one.
- Also needed for the splash: the launch splash starts from `launchingAppId` / `launchOrigin` changes. Writing
  the same app and rect twice emits no signal, so a second launch of the same icon only zooms once the
  window exists (no splash). `ShellState.launchSerial` would fix that.
- Workaround meanwhile: the zoom is used only when `launchingAppId` equals the new window's appId and
  the rect is non-empty; otherwise a centred zoom is played.

## Rounded clipping for client surfaces
- Status: open
- Need: a core `RoundedClip` item (or `AppSurfaceView.radius`) that clips a Wayland surface to a rounded
  rect without an offscreen layer when the shader path is available.
- Why: cards in the switcher and the shrinking app need rounded corners. Today SwitcherCard wraps the
  surface in `layer.enabled` + `MultiEffect` mask while the corners are visible (only during gestures and
  the switcher), which costs an offscreen pass per visible card on a mid-range GPU.
- Proposed API: `AppSurfaceView { cornerRadius: 24 }` implemented with a single clip shader on the
  surface texture (no layer), falling back to square corners in the software renderer.
- Workaround meanwhile: layer + MultiEffect, enabled only while the radius is above half a pixel.

## Content-aware home indicator colour
- Status: open
- Need: the average luminance of the bottom strip of the foreground app (or of a client-provided hint).
- Why: the indicator pill is light or dark depending on what is under it. For mock windows the tint is
  known; for real clients we only know `ShellState.darkMode`, which an app may not follow.
- Proposed API: `AppWindowModel.activeBottomLuminance` (0..1, sampled at low rate via a 1x1 downscaled
  ShaderEffectSource of the surface) or a `ShellState.foregroundIsDark` property written by core.
- Workaround meanwhile: pill follows `ShellState.darkMode` for real clients, window tint for mocks.

## Core status (core/requests wave)

- Consume-once launch origin: **done (serial variant).** `ShellState.launchSerial` (int, read-only) is bumped once per launch request: on every write of a non-empty `launchingAppId` (same value included); `launchOrigin` writes and clearing the id do not bump. Write `launchOrigin` first, or call the atomic `ShellState.beginLaunch(appId, rect)`; the origin and id are then consistent when `launchSerialChanged()` fires. Use it to tell a fresh request from a stale one and to restart the splash for a second launch of the same icon. The clear-on-activate variant was not done: it would race with readers that need the origin after the window appeared.
- Rounded clipping for client surfaces: **deferred.** Needs a custom scene-graph item with a clip shader; not safe without a device to measure on.
- Content-aware home indicator colour: **deferred.** Needs a sampled readback of the client texture; revisit with the rounded-clip work.

## "Home pressed while home" signal (spec overlays 5.7, task C-2)
- Status: open (informational)
- Need: nothing new today: `ShellState.goHome()` already closes a folder / the app library / edit mode
  and otherwise sets `homePage = 0` and emits `homeRequested()`. A quick flick up from the bottom edge on
  the home screen calls it. If core adds a dedicated `homePressedWhileHome` signal (C-2), the flick will
  emit that instead.

## Home screen as the quick-switch hero (spec overlays 5.7)
- Status: open (P2)
- Need: a way for the switcher to slide the home screen layer sideways while the newest app comes in from
  the left (e.g. `Backdrops.underlay` translate, or a homescreen `switchOffset` read from ShellState).
- Workaround meanwhile: only the incoming app card moves; the home screen stays put under a light veil.

## Full-screen indicator test hook
- Status: informational
- `AppSwitcher.appFullscreen` defaults to `ShellState.appFullscreen` and can be overridden by tests,
  because mock windows cannot request full screen. A mock-window fullscreen flag in `AppWindowModel`
  (e.g. `addMockWindow(appId, title, color, fullscreen)`) would let tests drive the real path.
