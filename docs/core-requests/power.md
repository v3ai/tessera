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

## Telephony answer/hangup API
- Status: open
- Need: `Telephony.answer()`, `Telephony.hangup()`, caller id (`Telephony.callerName`, `callerNumber`).
- Why: the incoming-call card currently writes `Telephony.callState` directly and shows the operator name.
- Workaround meanwhile: direct property write (works in mock).

## Power key owner and ShellState.screenOn
- Status: open
- Need: ShellState.screenOn is written by `power` (PowerController); `shell/Main.qml` home key handler should ignore input while `!ShellState.screenOn`.
- Why: avoid home-key actions on a blanked screen.
