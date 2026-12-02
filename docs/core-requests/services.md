# Core requests: services (telephony)

Owner: `services-telephony` (Telephony facade, call and SMS models, call UI).
Everything below needs a change outside `modules/services/**` (shell, core,
other modules). The telephony side is complete and tested; until the shell slot
(section 1) lands the call UI exists but is not mounted, so a real phone cannot
show a call yet. **Section 1 is the one that blocks the device.**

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
vocabulary. The overlay needs nothing else from the shell.

Behaviour contract (tested in `modules/services/tests/tst_telephony.qml`):

- The knob of the slider follows the finger 1:1 (relative to the grab point), never
  leaves the track, and is caught by a touch-down while it is still springing back.
- A haptic `Haptics.impact(Medium)` fires once when the knob crosses 80 % of its
  travel (`threshold`), a `selection()` tick when it is pulled back below it.
- Release past the threshold, or a decisive flick (projected rest position beyond
  110 % of the travel after at least 35 %), answers; otherwise the knob springs back
  carrying the release velocity.
- While ringing a double haptic tap repeats every 1.6 s.
- Call waiting (`Telephony.callWaiting`): the slider is replaced by Hold & Accept,
  End & Accept and Decline. A refused answer (`Telephony.callActionFailed("accept")`)
  springs the slider back.
- Hardware: the power key should decline a ringing call (`Telephony.hangup()`),
  volume keys should silence the ring pattern (not implemented: needs HardwareKeys
  routing through the shell).

## 1b. Drive telephony through `simulate*`, not by assignment (power, statusbar)

`Telephony` properties are read-only facade state (they come from the modem, or from
the mock). Two modules still assign them and fail (`Cannot assign to read-only
property "callState"` / `"available"`):

- `modules/power/qml/PowerLayer.qml` (`Telephony.callState = ...` in its Accept/Decline
  buttons) and `modules/power/tests/tst_power.qml`
- `modules/statusbar/tests/tst_statusbar.qml` (`Telephony.available`, `.simPresent`,
  `.signalStrength`, `.callState`)

Replacement, all mock-only (they return false on a real backend):

```qml
Telephony.simulateModem({available: true, simPresent: false, operatorName: "Net",
                         technology: "LTE", roaming: false})   // any subset
Telephony.simulateSignal(1.0)
Telephony.simulateIncomingCall("+49 151 111", "Maya")           // callState "ringing"
Telephony.dial("1"); Telephony.simulateRemoteAnswer()           // callState "active"
Telephony.resetMock()                                           // in init() / cleanup()
```

Power's own incoming-call card duplicates `CallOverlay`; please drop it. With the call
slot mounted (section 1) the overlay answers and declines through `Telephony.accept()` /
`Telephony.hangup()`; power only needs to read `Telephony.callState` to keep the screen
on during a call.

## 1c. Call tokens (core, optional)

The call UI keeps a few sizes in the local singleton `modules/services/qml/CallStyle.qml`
(round button 72, avatar 120, pill 56, glyph colour on a saturated disc). If core adds
matching `Theme` tokens, CallStyle can be deleted.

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
  call (`hold()` uses `Voice.HoldAndAccept`: it swaps with a held call and returns false
  otherwise; `Telephony.canHold` tells the UI); a waiting call (state 6) cannot be
  answered with `Call.Accept`, so `Telephony.accept()` uses `Voice.HoldAndAccept` and
  `acceptWaiting(true)` uses `Voice.HangupAndAccept`; no read flag for SMS (stored messages count as read at
  startup, new ones are unread until `markThreadRead`); message order within one
  second follows arrival.
- Environment overrides for tests: `TESSERA_MM_BUS`, `TESSERA_CALLAUDIO_BUS` (bus
  addresses).

## 9. Follow-ups, not done in services

- Compact banner (accept / decline buttons) for an incoming call while the phone is
  unlocked and in use; needs the notification/banner presenter and `ShellState.locked`.
- Ringtone (section 6), call pill in the status bar to return to a call (section 3),
  contact names (section 7).


## Core status (core/requests wave)

- 1. Mount the call layer: **done.** `ShellSlot { name: "call"; z: 55 }` with `CallOverlay`, between notificationcenter and statusbar; `call` is in the z-order comment and in `shell/tests/tst_shell.qml`. While power's compact banner is showing (`PowerLayer.useBanner`), the slot is hidden so ringing is not drawn twice (fixed after review: `Main.qml` read `slot.power.item.useBanner`, but the registry holds the PowerLayer itself, so the slot was never hidden; now `slot.power.useBanner`, covered by `test_unlockedCallShowsBannerNotFullScreenOverlay`). Hardware key routing (power key declines, volume silences) is not done.
- 1b. `simulate*` instead of assignment: **already done** by the integration pass.
- 1c. Call tokens: **done.** `Theme.call.{buttonSize, avatarSize, avatarGlyph, pillHeight, sliderHeight}`; `CallStyle.qml` can forward to them or be removed.
- 2. ShellState additions: **done.** `ShellState.callActive` (bool) is bound by the shell to `Telephony.callState !== "idle"`. Calls also wake the screen (`requestWake("call")`).
- 3. to 9.: other owners (statusbar, lockscreen/setup, notifications, audio, apps, packaging); **no core change.**

## Input while the panel is blanked by proximity (S-4)
- Status: open
- Need: the shell ignores touches while `Display.blankedByProximity` (an input shield above everything, or
  dropping touch events in the compositor), so a cheek cannot press End or Mute.
- Why: apps-comm 3.7 / S-4. Display only owns the backlight.

## Phone merges the shell call log (S-2 follow-up, apps/phone)
- Status: open
- Need: `apps/phone` `CallLog` reads `$XDG_DATA_HOME/tessera/calls.json` (format in modules/services/README.md)
  and merges rows by `id` without duplicates.

## Create LiveActivities at startup (SV-1)
- Status: open
- Need: the shell instantiates the `LiveActivities` singleton at startup (e.g. a reference in Main.qml) so
  `org.tessera.LiveActivities1` is on the session bus before the lock screen or notifications read it.
- Why: the store is created lazily on first use; apps may start activities before any UI shows one.

## Face unlock, passcode and network time (biometrics SV-1 to SV-5, device bug P2)

Services side done: `PasscodeAuth`, `tessera-chauthtok`, `FaceAuth`, `AuthService`
(`org.tessera.Auth1`), `tessera-faced` (`org.tessera.FaceEngine1`), `NetworkTime`. See
modules/services/README.md. What other owners need to do:

### A. Shell: start AuthService (required for Settings)
- Status: open
- Need: `shell/Main.qml` calls `AuthService.start()` once at start-up (e.g. in
  `Component.onCompleted`), so `org.tessera.Auth1` is on the session bus before Settings asks
  for it. It returns false (and does nothing) in mock mode or outside the compositor.
- Why: AuthService is created lazily. FaceAuth also starts it when the lock screen first
  touches FaceAuth, but until LS-2 lands nothing does.

### B. Lockscreen (LS-1 / LS-2)
- Status: open
- `LockAuth` forwards to `PasscodeAuth` (same properties; `verified`, `changeFinished`,
  `lockoutSecondsFor`); the pad calls `PasscodeAuth.learnFormat(code)` after a correct code.
- Calls `FaceAuth.notePasscodeUnlock()` after a passcode unlock and
  `FaceAuth.noteUnlock("face")` after a face unlock (an unnoted unlock is inferred, but the
  note is exact). Swipe-up without the pad when `FaceAuth.matched`; `FaceAuth.scan("tap")` on
  the padlock, `scan("pad")` on the face key; reason text from `FaceAuth.requireReason`.
- `PasscodeAuth` already migrates `lockscreen.conf [lock] passcode` and `[state]`.

### C. Power (PW-1)
- Status: open
- `FaceAuth.scan("wake")` on the power-key press while blanked (allowed before `screenOn`
  turns true); opening the power menu already forces "lockdown" through
  `ShellState.powerMenuOpen`, an explicit `FaceAuth.requirePasscode("lockdown")` is harmless.

### D. Spec wording (docs owner)
- Status: done (integration: spec 3.3 / 3.4 updated)
- The FaceEngine1 scan option `noFaceTimeoutMs` (spec 3.4 / 6.3) is implemented as
  `noFaceLimitMs`: the spelled-out name contains a video-call trademark that `legal.names`
  rejects. Please rename it in docs/specs/biometrics.md.
- Extensions to document: `Auth1.EnrolBeginAlternate(s token) -> u`,
  `FaceEngine1.EnrolBeginAlternate(s previewDest) -> u`, `FaceEngine1.AddAdaptive(u id) -> b`,
  GetInfo key `alternate`; Auth1 errors `.NotAuthorized`, `.NotAllowed`, `.Unavailable`, `.Busy`.

### E. Packaging (PK-1, PK-2, PK-3)
- Status: done (packaging: options="suid", chmod 4755, pam.d tessera + tessera-passwd, tessera-face subpackage, 50-tessera-time.rules in postmarketos-ui-tessera)
- `tessera` APKBUILD: install `build/bin/tessera-chauthtok` (CMake installs it to
  `/usr/libexec/tessera/tessera-chauthtok`), then `chmod 4755` it in `package()`,
  `options="suid"`; ship `/etc/pam.d/tessera` with `nodelay` on the auth line and
  `/etc/pam.d/tessera-passwd` (spec 4.2, 4.5).
- `tessera-face` subpackage: `/usr/libexec/tessera/tessera-faced`,
  `/usr/share/dbus-1/services/org.tessera.FaceEngine1.service` (generated by CMake), the two
  ONNX models and their LICENSE files in `/usr/share/tessera/face/`
  (`modules/services/faced/fetch-models.sh` lists URLs and sha256; pin the Hugging Face
  revision); makedepends `opencv-dev libcamera-dev`, depends `libcamera libcamera-ipa`.
  CMake prints "services: building tessera-faced" when both are found.
- Network time: polkit rule so the phone's session may set the clock without a prompt,
  e.g. `/usr/share/polkit-1/rules.d/50-tessera-time.rules`:

  ```js
  polkit.addRule(function(action, subject) {
      if ((action.id == "org.freedesktop.timedate1.set-time" ||
           action.id == "org.freedesktop.timedate1.set-ntp") &&
          subject.local && subject.active) {
          return polkit.Result.YES;
      }
  });
  ```
  Without it `NetworkTime.lastResult` is "denied" and one warning is logged.

### F. Settings (ST-1, ST-2)
- Status: open
- `AuthClient` over `org.tessera.Auth1` as listed in the README; `EnrolProgress` /
  `EnrolPreview` / `EnrolFinished` arrive as unicast signals from the shell's connection
  (sender = owner of `org.tessera.Auth1`). `ticks72[i]` is mark i = head-turn angles
  [5i, 5i + 5) degrees, counter-clockwise from the user's right on the mirrored preview.

### G. Spec wording: camera orientation and exposure (docs owner, fix/face-preview)
- Status: open
- The face preview on the FP4 was upside down and dark. Implemented in `modules/services/faced`
  (see the README's "Frames" and "Camera start" items); please bring docs/specs/biometrics.md in line:
- 6.1 Orientation: libcamera's `properties::Rotation` / `CameraConfiguration::orientation` is the
  **counter-clockwise** turn that makes a frame upright (EXIF meaning). The FP4 front imx576 reports
  90 (device tree `rotation = <90>`), so its frames need 90 degrees counter-clockwise (270 in Qt's
  clockwise `QTransform::rotate`). Applying it clockwise turned faces upside down. Drop the "fall
  back to 270" estimate: libcamera always reports a value (0 when the driver has none), and the
  engine reads the configuration's orientation after `validate()` with `Rotate0` requested.
  `[camera] rotation=` is the counter-clockwise override.
- 6.1 Controls: AE / gain auto where offered (`AeEnable`, `ExposureTimeMode`, `AnalogueGainMode`),
  frame duration 33-66 ms where `FrameDurationLimits` is offered (the 33 ms cap left the software
  ISP's AGC no room indoors); frames are dropped until AE settles (2 frames, then converged /
  steady for 3 frames / 500 ms).
- 6.2: frames with mean luma < 90 are lifted (percentile stretch, gain <= 4x, gamma towards 110)
  before detection, matching and the preview; `tooDark` / `dark` judge the lifted luma unless the
  camera's mean is < 15.
- 6.7: the template file gains `"frames": "upright"`; files without it need re-enrolment.
- 8.3: the enrolment preview arrives mirrored from the engine; the sheet shows it as is (it used
  to mirror it a second time, which showed an unmirrored picture).
