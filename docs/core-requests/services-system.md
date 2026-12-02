# Core request: services-system (Battery, Audio, Display, Rotation, Media, Flashlight)

Owner: `services-system`. The facades and their real backends are complete and
tested; these items need changes outside the files this owner may edit.

## 1. Apply ShellState.orientation (shell, required for rotation to be visible)

`Rotation` writes `ShellState.orientation` (0/90/180/270, clockwise degrees the
UI needs to stay upright) whenever the accelerometer reports a new posture and
`ShellState.rotationLocked` is false. Nothing rotates the shell root yet; the
compositor also has to rotate its output/client configure sizes. Proposal:
`shell/Main.qml` wraps the UI in an item rotated by `ShellState.orientation`
with a spring (Motion preset) and swaps width/height for 90/270.

## 2. Night shift tint (shell/wallpaper)

`Display.nightShift` is only a flag; there is no gamma control through logind.
A warm full-screen multiply overlay at the top of the compositor stack driven
by `Display.nightShift` (and a schedule in settings) would implement it.

## 3. Low Power Mode, refresh and animation load (core/power)

Display already dims its automatic brightness curve by 20 % in Low Power Mode.
Capping the animation frame rate (e.g. `QSGRenderLoop`/`ShellState.lowPowerMode`
-> 30 fps for non-gesture animations) belongs in core.

## 4. Silent mode consumers (notifications, call overlay)

`Audio.silentMode` is the shell-level ringer switch (the FP4 has no hardware
switch); the Control Center toggles it. Ringtone and notification-sound code
should read it, and `Haptics` should keep vibrating for calls when it is on. Owners: modules/notifications
(banner and message sounds) and modules/telephony/call overlay (ringtone) must
honour `Audio.silentMode`; services does not (and cannot) mute PipeWire for it.

## 5. Permissions on device (packaging)

Brightness works unprivileged through logind (`SetBrightness` on the
session); the torch LED needs the same, which logind supports for the `leds`
subsystem. `iio-sensor-proxy` and `upower` must be running (postmarketOS
packages `iio-sensor-proxy`, `upower`, `wireplumber`, `pipewire-tools` for
`wpctl`).

## 6. Bind Media.position only while it is shown (lockscreen)

Status: done (integrate/round3): `LockMediaPlatter.shownPosition` reads `Media.position` only while
the platter is visible (the lock screen is hidden while unlocked).

`LockMediaPlatter` binds `Media.position` for its elapsed/remaining labels and the bar,
also while the lock screen is hidden (unlocked). `Media.position` now changes once a
second while playing (at the track's whole seconds) and not at all while the screen is
off, but each change still renders the whole shell once, also on the home screen or in
an app (idle shell with a player playing: 1 frame/s; was 4). Please read it only while
the platter is on screen, e.g. `readonly property real shownPosition: scrubbing ?
_scrubPosition : (root.visible && ShellState.locked ? Media.position : _frozen)`, or
let services know who watches (a `Media.trackPosition` counter could be added on request).

## Core status (core/requests wave)

- Apply `ShellState.orientation`: **deferred.** Rotating the UI root also needs compositor output and client configure rotation; too large to do safely without a device.
- Night shift tint: **done.** `shell/Main.qml` draws a warm full-screen wash (`Theme.nightShiftTint`, objectName `nightShift`, z 105, touch-transparent) that fades in with `Display.nightShift`.
- Low Power Mode frame rate cap: **deferred** (needs render-loop work on device).
- Silent mode consumers: **declined for core** (notifications and call overlay owners).
- Permissions on device: packaging.
