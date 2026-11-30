# Core request: telephony (services-telephony)

Owner: `services-telephony` (Telephony facade, call and SMS models, call UI).
Everything below needs a change outside `modules/services/**` (shell, core,
other modules). The telephony side is complete and tested; until these land the
call UI exists but is not mounted.

## 1. Mount the call layer above the lock screen (shell, required)

A phone that cannot ring is not a phone. `CallOverlay` (module Tessera.Services,
`modules/services/qml/CallOverlay.qml`) is the whole call UI: ringing screen with
slide-to-answer and Decline, and the in-call screen (mute, keypad/DTMF, speaker,
hold, End). It reads `Telephony`, writes no ShellState, is invisible and does not
take touches while `Telephony.callState === "idle"`, and swallows touches while a
call exists.

Please add to `shell/Main.qml`, between `notificationcenter` (50) and `statusbar`
(60) so the status bar stays visible on top of it and the lock screen and every
panel sit below it:

```qml
ShellSlot { name: "call"; z: 55; sourceComponent: Component { CallOverlay {} } }
```

and list `call` in the z-order comment and in the ShellSlot `disabledSlots`
vocabulary. A complete example with the other call-related hooks is in
`docs/core-requests/telephony-incoming-call.qml`.

Behaviour contract (tested in `modules/services/tests/tst_telephony.qml`):

- The knob of the slider follows the finger 1:1 (relative to the grab point), never
  leaves the track, and is caught by a touch-down while it is still springing back.
- A haptic `Haptics.impact(Medium)` fires once when the knob crosses 80 % of its
  travel (`threshold`), a `selection()` tick when it is pulled back below it.
- Release past the threshold, or a decisive flick (projected rest position beyond
  110 % of the travel after at least 35 %), answers; otherwise the knob springs back
  carrying the release velocity.
- While ringing a double haptic tap repeats every 1.6 s.
- Hardware: the power key should decline a ringing call (`Telephony.hangup()`),
  volume keys should silence the ring pattern (not implemented: needs HardwareKeys
  routing through the shell).

## 2. ShellState additions (core)

None are required for the overlay to work. To integrate with the rest of the shell:

| Property | Why |
|----------|-----|
| `callActive` (bool, read-only, derived from `Telephony.callState != "idle"`) | lets the shell keep the screen on, stop auto-lock, and lets the lock screen skip its own unlock animation while a call UI is above it |
| `callOnLock` | not needed: the overlay is above the lock screen, an answered call does not unlock the phone |

Until then the shell can read `Telephony.callState` directly.

## 3. Status bar (statusbar module)

- Use `Telephony.signalBars` (0..4 integer) for the cellular indicator instead of
  `signalStrength` (0..1, kept for compatibility). `Telephony.simPresent === false`
  should show "No SIM", `Telephony.simLocked` should show "SIM locked",
  `Telephony.available === false` nothing.
- During a call outside the overlay (e.g. the user went home from the call screen,
  once the shell supports that) show the green call pill with `Telephony.callDuration`.

## 4. SIM PIN / PUK entry (setup or lockscreen module)

`Telephony.lockState` is `"pin"`, `"puk"` or `"blocked"` (also `simLocked`);
`pinRetries` / `pukRetries` are what is left (-1 unknown). Entry UI should call:

```qml
Telephony.unlockPin(pin, function (ok, retriesLeft, lock) { ... })
Telephony.unlockPuk(puk, newPin, function (ok, retriesLeft, lock) { ... })
```

`lock` is the lock still asked after the attempt (`"puk"` after the last wrong PIN,
`"blocked"` when the PUK is exhausted, `"none"` on success). Both also emit
`Telephony.unlockFinished({ok, lock, retries})`. A PIN pad that follows the
lock-screen passcode look is the natural place (lockscreen owner).

## 5. Notifications module

`Telephony` emits the events the notification store needs, no polling:

- `incomingCall(number, name)` - for a lock-screen "Incoming call" card if wanted
- `callEnded(number, duration, incoming, answered)` - post a **missed call**
  notification when `incoming && !answered`
- `messageReceived(number, text)` - post a message banner (`unreadMessages` is the
  badge count for the Messages icon)

## 6. Ringtone and sounds (audio / power)

The overlay only vibrates (via `Haptics`). A ringtone needs the audio owner to play
a sound while `Telephony.callState === "ringing"` and honour `Audio.silentMode`
(silent: vibrate only). Call audio routing during a call goes through callaudiod
(`org.mobian_project.CallAudio`, session bus): `Telephony.setSpeaker()`,
`setMuted()`; `Telephony.callAudioAvailable` is false when the daemon is not running
(the buttons still toggle the flags, nothing is routed).

## 7. Apps (dialer, messages)

The Phone and Messages apps are separate clients; the API they use:

- calls: `Telephony.dial(number)`, `calls` (CallModel: number, name, state,
  direction, startedAt, duration), `currentNumber`, `callDuration`
- SMS: `Telephony.threads` (key, number, lastText, lastTimestamp, lastIncoming,
  unread, count; newest first), `Telephony.conversation(number)` (chronological
  message model for one thread), `sendSms(number, text)`, `markThreadRead(number)`,
  `deleteMessage(id)`, `deleteThread(number)`

Contact names are not resolved yet (no contacts store): `name` is empty on real
backends. A contacts provider should set it; the model already prefers it.

## 8. System / packaging

- Real backend: ModemManager over the **system bus** (`org.freedesktop.ModemManager1`).
  The shell user needs D-Bus access to it (the stock postmarketOS policy allows
  members of `plugdev`/`wheel`; Voice and Messaging also need the modem to be enabled,
  which the OS does at boot).
- callaudiod must be installed and running in the user session for call audio.
- Known ModemManager limits, documented in `mmtelephony.h`: no hold for a single
  call (`hold()` uses `Voice.HoldAndAccept`, so it works with a waiting/held call and
  returns false otherwise); no read flag for SMS (stored messages count as read at
  startup, new ones are unread until `markThreadRead`); message order within one
  second follows arrival.
- Environment overrides for tests: `TESSERA_MM_BUS`, `TESSERA_CALLAUDIO_BUS` (bus
  addresses).
