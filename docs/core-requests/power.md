## Idle inhibitors from the compositor
- Status: open
- Need: shell/Compositor.qml declares `IdleInhibitManagerV1 {}` but nothing uses it.
- Why: a client holding a Wayland idle inhibitor (video, navigation) must keep the screen on.
- Proposed API: bind the manager's inhibitor count to `PowerController.idleInhibitors` (or call `PowerController.inhibitIdle()/uninhibitIdle()` per inhibitor).
- Workaround meanwhile: the counter API exists and is tested; nothing in the shell drives it yet.

## Notification wake
- Status: open
- Need: notifications calls `PowerController.wakeForEvent()` (Tessera.Power singleton) on `NotificationStore.posted` when locked and not in DND. Needs a DAG edge notifications -> power or a ShellState signal.
- Why: a notification on a blanked phone lights the screen.
- Proposed API: `ShellState.wakeRequested()` signal handled by PowerController, or the DEPENDS edge.
- Workaround meanwhile: none.

## Power key owner and ShellState.screenOn
- Status: open
- Need: ShellState.screenOn is written by `power` (PowerController); `shell/Main.qml` home key handler should ignore input while `!ShellState.screenOn`.
- Why: avoid home-key actions on a blanked screen.

## Top-most "blank" slot
- Status: open (worked around)
- Need: a shell slot above setup (95), keyboard (100) and touches (110), e.g. `ShellSlot { name: "blank"; z: 120 }`, that PowerLayer (or a second power component) fills.
- Why: the black cover must hide everything. PowerLayer currently reparents its cover to the window content item at z 100000, which works but bypasses the slot system.
- Workaround meanwhile: cover parented to `Window.window.contentItem`.

## Stop rendering and frame callbacks while the screen is off
- Status: open
- Need: shell/Compositor: when `ShellState.screenOn` is false, stop `QQuickWindow` updates and stop sending `wl_surface.frame` callbacks to clients (or mark the output off).
- Why: with KMS DPMS the panel is dark, but the scene graph keeps rendering and clients keep drawing, which costs battery.
- Workaround meanwhile: none.

## Mount the call UI in the shell
- Status: open
- Need: `ShellSlot { name: "call"; z: 55; sourceComponent: Component { CallOverlay {} } }` (see telephony.md). Until then PowerLayer instantiates the services `CallOverlay` itself (plus its own compact banner for unlocked ringing); when the slot exists, remove the CallOverlay instance from `PowerLayer.qml` and keep the banner.
- Why: one call UI, mounted by the shell.

## Display service backlight backend
- Status: open (services)
- Need: `Display` real backend (logind SetBrightness) so power can ask for brightness instead of talking to logind itself, and a "dim" level for the dim stage.
- Why: the dim stage currently only paints a 60 % black scrim; lowering the backlight would save more power.

## Silence ringer hook
- Status: open
- Need: `CallOverlay`/`IncomingCall` exposing a `silenced` property (or `Telephony.silenceRinger()`), so power need not override `IncomingCall.ringing` through a Binding on its child.
- Why: first power-key press silences the ring pattern.

## Core status (core/requests wave)

- Idle inhibitors from the compositor: **deferred.** Qt 6.10's `IdleInhibitManagerV1` exposes no inhibitor list or count to QML/C++ (it is a bare extension), so there is nothing to bind to `PowerController.idleInhibitors`. Needs our own `zwp_idle_inhibit_manager_v1` implementation.
- Notification wake: **done.** `ShellState.requestWake(reason)` / `wakeRequested`; the shell routes it to `PowerController.wakeForEvent()` and fires it for notification banners and incoming calls. No DAG edge needed.
- Home key on a blanked screen: **done.** `shell/Main.qml` ignores the home key while `!ShellState.screenOn` (or locked).
- Top-most blank slot: **deferred.** Power's cover on the window content item works; moving it into a z 120 slot needs a power change in the same commit. Not done to avoid a half-move.
- Stop rendering while the screen is off: **deferred** (needs a device to verify).
- Mount the call UI in the shell: **done.** Slot `call` at z 55 in `shell/Main.qml` (see services.md). `PowerLayer` now instantiates its own `CallOverlay` only when no `slot.call` exists (module tests, tessera-shot --component); in the shell it uses the shared overlay for the ring-silencing binding and `useBanner` hides the shared overlay while the compact banner is up (the shell reads `Registry.object("slot.power").useBanner`; test in `shell/tests/tst_shell.qml`).
- Display backlight backend: **declined for core** (services).
- Silence ringer hook: **deferred** (services: `CallOverlay`/`Telephony.silenceRinger()`); the Binding workaround keeps working with the shared overlay.

## Face unlock wake intent (biometrics spec 2.3, 5.1, task PW-1)
- Status: done in power; info for services
- `PowerController.faceAuth` resolves services' `FaceAuth` singleton by name (else Registry `"FaceAuth"`, the lock
  screen's stand-in). A power-key press while blanked calls `scan("wake")` before `wake()`; `powerMenuOpen` becoming
  true calls `requirePasscode("lockdown")`. FaceAuth must ignore `scan` when not locked or not allowed (power does not
  check). Notification / call wakes go through `wakeForEvent()` and are left to FaceAuth's own `screenOn` trigger
  (reason `event`).
