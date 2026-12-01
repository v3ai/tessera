# Tessera.Services (services)

Facades over system services. Every facade has `backend` ("mock" now) and mock values in TESSERA_MOCK=1.

Status: real backends + mocks + tests for Battery (UPower), Network (NetworkManager), Bluetooth (BlueZ), Audio (wpctl/pactl), Display (sysfs/logind), Rotation (iio-sensor-proxy), Media (MPRIS), Flashlight and a complete Telephony (ModemManager backend + mock, call and SMS models, call overlay). The call overlay is not mounted in the shell yet (`docs/core-requests/services.md`, section 1).

## Owner scope

The agent owning this module may edit only:

- `modules/services/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/services.md` (requests for changes in core, the shell or other modules)

Shell slot: none; facades are C++ singletons.

## Public QML API (`import Tessera.Services`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Battery** (backend "mock", "upower" or "none")
  - level, charging, pluggedIn, timeToEmpty, timeToFull, present
- **Network** (backend "mock" or "networkmanager"; KF6 NetworkManagerQt)
  - available, wifiAvailable, cellularAvailable, airplaneMode, wifiEnabled, wifiConnected, wifiSsid, wifiStrength, cellularEnabled, cellularConnected, cellularStrength, cellularTechnology, hotspotEnabled, hotspotSsid, hotspotPassword, vpnActive, scanning, connectingSsid, lastError
  - accessPoints (list of maps) and accessPointModel (AccessPointModel: ssid, strength, secured, known, connected, connecting; connected first, then strongest)
  - airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled and wifiConnected are writable. Airplane mode turns Wi-Fi, the modem radio and Bluetooth off and restores what was on when it ends. cellularEnabled is the mobile data switch (the modem stays up for calls and SMS)
  - connectToNetwork(ssid, password, callback(ok, error)), disconnectWifi(), forget(ssid), scan(); signal connectFinished(ssid, ok, error)
- **Bluetooth** (backend "mock" or "bluez"; KF6 BluezQt)
  - available, enabled (writable), connected, discovering, devices (list of maps) and deviceModel (DeviceModel: name, address, type, paired, connected, connecting, rssi; connected, then paired, then nearby by signal)
  - connectDevice(address), disconnectDevice(address), startDiscovery(), stopDiscovery(), forget(address)
  - pairing: pair(address, callback(ok, error)); when the remote shows a passkey, pairingAddress/pairingName/pairingPasskey are set and pairingRequested(address, name, passkey) fires; answer with confirmPairing(true|false); cancelPairing(). A freshly paired device is connected right away. lastError
- **Audio** (backend "mock", "wpctl", "pactl" or "none")
  - volume, muted, silentMode (shell-level ringer silence; FP4 has no switch), outputName, step, available, outputs ([{id, name, active}])
  - volumeUp(), volumeDown() - wired to HardwareKeys; setOutput(id), refresh()
- **Display** (backend "mock", "sysfs" or "none")
  - brightness, autoBrightness, nightShift, available, lightSensor, ambientLux
- **Rotation** (backend "mock", "sensorproxy" or "none")
  - available, orientation (clockwise degrees the UI needs: left-up = 270, right-up = 90)
- **Media** (backend "mock" or "mpris")
  - hasPlayer, playing, title, artist, album, artUrl, playerName, position, length, canGoNext, canGoPrevious
  - playPause(), next(), previous(), seek(seconds)
- **Telephony** (backend "mock" or "modemmanager"; details in `docs/core-requests/services.md`)
  - available, simPresent, simLocked, lockState ("none"|"pin"|"puk"|"blocked"), pinRetries, pukRetries, operatorName, signalStrength (0..1), signalBars (0..4), technology, roaming (all read-only)
  - callScreenParked (the in-call screen is minimised to the status bar pill; `parkCallScreen()` / `unparkCallScreen()`, cleared when the call ends or another rings), callState ("idle"|"ringing"|"dialing"|"active"|"held"), calls (CallModel; a row state can also be "waiting"), currentNumber, currentName, callDuration, onHold, canHold, swapAvailable, callWaiting, speaker, muted, callAudioAvailable
  - threads (ThreadModel), messages (MessageModel), unreadMessages, conversation(number)
  - dial, accept, acceptWaiting(endActive), hangup, hold, sendDtmf, setSpeaker, setMuted, unlockPin(pin, cb), unlockPuk(puk, newPin, cb), sendSms, deleteMessage, deleteThread, markThreadRead
  - signals incomingCall, callEnded, callActionFailed(action), messageReceived, unlockFinished
  - mock only (false on a real backend; the properties above cannot be assigned, drive them with these): simulateIncomingCall/RemoteAnswer/RemoteHangup/Sms/Signal/Sim, simulateModem({available, simPresent, operatorName, technology, roaming}), simulateModemPresent/SimPresent, advanceClock, resetMock
  - ModemManager: calls arrive through Voice.CallAdded/CallDeleted and messages through Messaging.Added/Deleted (the ObjectManager only exports modems); a waiting call is answered with Voice.HoldAndAccept / HangupAndAccept
  - QML (module Tessera.Services): `CallOverlay` (the shell layer: IncomingCall with slide-to-answer, InCallScreen), `SlideToAnswer`
    - In-call screen (apps-comm spec 3.7): 3 x 2 grid of 76 pt buttons, columns at W/2 -/+ 106, row 2 centre at H - 113,
      row 1 112 pt above. objectNames (with `row`/`column` properties): `callSpeaker` `callMute` `callKeypad` /
      `callHold` `callEnd` `callMessage`; also `inCallName`, `inCallStatus`, `inCallAvatar` (known contacts),
      `inCallMinimize`, `dtmfKeypad`, `dtmfTyped`, `key0`..`key#`, `hideKeypad`, `callControls`.
    - After a placed or answered call ends, "Call Ended" (or "Call Failed") stays for 1.2 s with the buttons
      disabled, then the screen slides down (`CallOverlay.ended`). A missed ring has no ended state.
    - Message opens `sms:<number>` (handler of `x-scheme-handler/sms`, else Messages) and parks the call screen;
      `InCallScreen.lastMessageUri` records it.
- **Flashlight** (backend "mock", "sysfs" or "none")
  - available, on, intensity, levels

## Call log and proximity (apps-comm S-2, S-4)

- `Telephony.callLogPath()` / `setCallLogPath(path)` / `callLog()`: every finished call (rings nobody
  answered as "missed") is appended to `$XDG_DATA_HOME/tessera/calls.json` as
  `{id, number, name, direction: "out" | "in" | "missed", time (start, ms), duration (s)}`, newest last,
  at most 500 rows. Not written in mock or ephemeral sessions unless a path is set. The Phone app merges it
  by `id` (apps/phone follow-up).
- `Display.proximitySensor`, `proximityNear`, `blankedByProximity`: while a call is dialing, active or held,
  Display claims iio-sensor-proxy's proximity sensor (`ClaimProximity`) and takes the panel dark while
  something is near; a ringing phone is never blanked. `Display.simulateProximity(near)` (mock only).

## Live activities (lockscreen spec 13.1, SV-1)

- `LiveActivities` (C++ `LiveActivityStore`, a list model, newest first; roles `activityId`, `appId`,
  `appName`, `iconName`, `template`, `attributes`, `activityState`, `relevance`, `staleTime`, `stale`,
  `phase`, `startTime`, `endTime`, `dismissAt`, `accent`, `background`, `actions`).
- `start(appId, template, attributes, state, relevance, staleMs, options)` -> id (0 + `lastError` when
  rejected), `update(id, state, alert, staleMs)`, `end(id, finalState, dismissMs)` (0 default 4 h, -1 now),
  `dismiss(id)` (user swipe, emits `dismissed`), `invokeAction(id, key)` (emits `actionInvoked`), `get(id)`.
- Templates: progress, timer, score, call, media, generic. Limits: attributes + state <= 4 KB, 5 live per
  app, 2 actions, auto-end 8 h after start, ended ones stay <= 4 h and never past 12 h after start; stale
  after `staleTime` until fresh data arrives.
- An alerting update while locked calls `ShellState.requestWake("activity")`; `alerted(id)` lets the
  notifications module show a banner when unlocked.
- D-Bus: `org.tessera.LiveActivities1` at `/org/tessera/LiveActivities` (session bus, not in mock mode):
  `Start(s app_id, s template, a{sv} attributes, a{sv} state, d relevance, x stale_ms) -> u`,
  `Update(u id, a{sv} state, b alert, x stale_ms)`, `End(u id, a{sv} final_state, x dismiss_ms)`, signals
  `ActionInvoked(u id, s key)`, `Dismissed(u id)`; rejected calls return `InvalidArgs`.
- Mock: `TESSERA_MOCK_LIVE=1` seeds a timer and a delivery. Tests: `setNow(ms)` / `advanceClock(ms)`.

## ShellState

Reads: lowPowerMode (Display auto-brightness runs 20 % dimmer), rotationLocked

Writes: orientation (Rotation; not while the rotation lock is on)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Real backends selected when TESSERA_MOCK is unset: UPower (Battery), NetworkManager (Network), BlueZ (Bluetooth), PipeWire/PulseAudio via wpctl or libpulse (Audio), sysfs backlight via logind SetBrightness (Display), iio-sensor-proxy (Rotation), MPRIS (Media), ModemManager (Telephony), sysfs LED (Flashlight)
- Each backend is optional at runtime: missing service -> `available: false`, never a crash
- Mock values unchanged (other modules' tests depend on them); tests for each real backend use a private dbus-daemon with a fake service where feasible
- API additions are fine; renames/removals need a core-request
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L services` passes with no QML warnings
- Existing tests in `modules/services/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/services/screens/` (light + dark where relevant), made with `tessera-shot` listed here; the Commands block below writes them: `telephony-incoming-{light,dark}.png`, `telephony-incall-{light,dark}.png`, `telephony-ended.png`, `telephony-keypad.png`, `telephony-waiting-{light,dark}.png`, `telephony-slide-mid.png`

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [x] Auto-brightness from ambient light sensor (logarithmic lux curve, glides, 4 % hysteresis)
- [x] Silent switch emulation (FP4 has none): `Audio.silentMode`, a shell-level flag the Control Center toggles and ringing/haptics code reads
- [x] Low Power Mode: Display's automatic brightness curve is 20 % dimmer. Lowering refresh rate / animation load is a shell/core concern (see docs/core-requests/services-system.md)

## System backends: implementation notes

- Battery/Display/Rotation use `PropWatcher` (GetAll + PropertiesChanged + service-owner watch); Media tracks every `org.mpris.MediaPlayer2.*` on the session bus and follows the one that started playing last. Absent services give `backend "none"` / `available false` and recover when the service appears.
- Brightness (backlight and torch LED) goes through logind `Session.SetBrightness` asynchronously; if logind refuses, the sysfs attribute is written directly.
- Audio shells out to `wpctl` (falls back to `pactl`), coalescing volume writes to one call per 40 ms, and follows external changes through `pactl subscribe`.
- Test hooks: `TESSERA_SYSTEM_BUS` / `TESSERA_SESSION_BUS` (bus address), `TESSERA_SYSFS_ROOT`, `TESSERA_WPCTL` / `TESSERA_PACTL`. `tst_systembackends` runs fake UPower, logind, sensor proxy, MPRIS players and wpctl on a private dbus-daemon.
- The C++ class behind QML `Display` is `DisplayService` (the X11 `Display` typedef clashes with Qt's GUI headers).

## Commands

```sh
scripts/build.sh && ctest --test-dir build -L services --output-on-failure
build/bin/tessera-shot --set '{"Battery":{"level":0.12}}' --out /tmp/lowbattery.png
build/bin/tessera-shot --out /tmp/shell.png            # whole shell with your module in place

# telephony screenshots (mock backend)
C="--component Tessera.Services/CallOverlay"
for m in light dark; do
  build/bin/tessera-shot $C --$m --after-ms 300 --out modules/services/screens/telephony-incoming-$m.png --script \
    '[{"js":"Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\")"},{"wait":900}]'
  build/bin/tessera-shot $C --$m --after-ms 300 --out modules/services/screens/telephony-incall-$m.png --script \
    '[{"js":"Telephony.dial(\"+49 30 1234567\"); Telephony.simulateRemoteAnswer(); Telephony.advanceClock(125000)"},{"wait":1200}]'
  build/bin/tessera-shot $C --dark --after-ms 0 --out modules/services/screens/telephony-ended.png --script \
    '[{"js":"Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\"); Telephony.accept(); Telephony.advanceClock(65000)"},{"wait":1200},{"js":"Telephony.hangup()"},{"wait":400}]'
  build/bin/tessera-shot $C --dark --after-ms 300 --out modules/services/screens/telephony-keypad.png --script \
    '[{"js":"Telephony.dial(\"+49 30 1234567\"); Telephony.simulateRemoteAnswer()"},{"wait":900},{"tap":[302,626]},{"wait":500},{"tap":[196,442]},{"tap":[302,442]},{"wait":300}]'
  build/bin/tessera-shot $C --$m --after-ms 300 --out modules/services/screens/telephony-waiting-$m.png --script \
    '[{"js":"Telephony.dial(\"+49 30 1234567\"); Telephony.simulateRemoteAnswer(); Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\")"},{"wait":900}]'
done
build/bin/tessera-shot $C --dark --after-ms 300 --out /tmp/unused.png --script \
  '[{"js":"Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\")"},{"wait":900},{"drag":{"from":[60,790],"to":[190,790],"ms":300,"release":false}},{"shot":"modules/services/screens/telephony-slide-mid.png"}]'
```
