# Tessera.Services (services)

Facades over system services. Every facade has `backend` ("mock" now) and mock values in TESSERA_MOCK=1.

Status: facades for Battery, Network, Bluetooth, Audio, Display, Rotation, Media, Flashlight and a complete Telephony (ModemManager backend + mock, call and SMS models, call overlay). The call overlay is not mounted in the shell yet (`docs/core-requests/services.md`, section 1).

## Owner scope

The agent owning this module may edit only:

- `modules/services/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/services.md` (requests for changes in core, the shell or other modules)

Shell slot: none; facades are C++ singletons.

## Public QML API (`import Tessera.Services`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Battery**
  - level, charging, pluggedIn, timeToEmpty, timeToFull, present
- **Network**
  - airplaneMode, wifiEnabled, wifiConnected, wifiSsid, wifiStrength, cellularEnabled, cellularConnected, cellularStrength, cellularTechnology, hotspotEnabled, vpnActive, accessPoints
  - connectToNetwork(ssid, password), scan()
- **Bluetooth**
  - available, enabled, connected, devices
  - connectDevice(address), disconnectDevice(address)
- **Audio**
  - volume, muted, silentMode, outputName, step
  - volumeUp(), volumeDown() - wired to HardwareKeys
- **Display**
  - brightness, autoBrightness, nightShift, available
- **Rotation**
  - available, orientation
- **Media**
  - hasPlayer, playing, title, artist, album, artUrl, playerName, position, length, canGoNext, canGoPrevious
  - playPause(), next(), previous()
- **Telephony** (backend "mock" or "modemmanager"; details in `docs/core-requests/services.md`)
  - available, simPresent, simLocked, lockState ("none"|"pin"|"puk"|"blocked"), pinRetries, pukRetries, operatorName, signalStrength (0..1), signalBars (0..4), technology, roaming (all read-only)
  - callState ("idle"|"ringing"|"dialing"|"active"|"held"), calls (CallModel; a row state can also be "waiting"), currentNumber, currentName, callDuration, onHold, canHold, swapAvailable, callWaiting, speaker, muted, callAudioAvailable
  - threads (ThreadModel), messages (MessageModel), unreadMessages, conversation(number)
  - dial, accept, acceptWaiting(endActive), hangup, hold, sendDtmf, setSpeaker, setMuted, unlockPin(pin, cb), unlockPuk(puk, newPin, cb), sendSms, deleteMessage, deleteThread, markThreadRead
  - signals incomingCall, callEnded, callActionFailed(action), messageReceived, unlockFinished
  - mock only (false on a real backend; the properties above cannot be assigned, drive them with these): simulateIncomingCall/RemoteAnswer/RemoteHangup/Sms/Signal/Sim, simulateModem({available, simPresent, operatorName, technology, roaming}), advanceClock, resetMock
  - ModemManager: calls arrive through Voice.CallAdded/CallDeleted and messages through Messaging.Added/Deleted (the ObjectManager only exports modems); a waiting call is answered with Voice.HoldAndAccept / HangupAndAccept
  - QML (module Tessera.Services): `CallOverlay` (the shell layer: IncomingCall with slide-to-answer, InCallScreen), `SlideToAnswer`
- **Flashlight**
  - available, on, intensity

## ShellState

Reads: lowPowerMode, rotationLocked

Writes: orientation (Rotation; not while the rotation lock is on)

Rules: write only the properties listed here; anything else -> core-request. Progress values (`*Progress`) are 0..1 while a finger drags and are reset to 0 on release; the matching `*Open` bool is the settled state.

## Acceptance criteria

- Real backends selected when TESSERA_MOCK is unset: UPower (Battery), NetworkManager (Network), BlueZ (Bluetooth), PipeWire/PulseAudio via wpctl or libpulse (Audio), sysfs backlight via logind SetBrightness (Display), iio-sensor-proxy (Rotation), MPRIS (Media), ModemManager (Telephony), sysfs LED (Flashlight)
- Each backend is optional at runtime: missing service -> `available: false`, never a crash
- Mock values unchanged (other modules' tests depend on them); tests for each real backend use a private dbus-daemon with a fake service where feasible
- API additions are fine; renames/removals need a core-request
- `scripts/build.sh` has no new compiler warnings; `ctest --test-dir build -L services` passes with no QML warnings
- Existing tests in `modules/services/tests/` keep passing (extend them, do not delete assertions without a core-request)
- Screenshots committed to `modules/services/screens/` (light + dark where relevant), made with `tessera-shot` listed here; the Commands block below writes them: `telephony-incoming-{light,dark}.png`, `telephony-incall-{light,dark}.png`, `telephony-waiting-{light,dark}.png`, `telephony-slide-mid.png`

## iOS behaviors TODO

Reference behaviors to reproduce in spirit (own art, own code, no Apple names or assets in code/UI):

- [ ] Low Power Mode lowers refresh/animations
- [ ] Auto-brightness from ambient light sensor
- [ ] Silent switch emulation (FP4 has none: CC toggle)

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
  build/bin/tessera-shot $C --$m --after-ms 300 --out modules/services/screens/telephony-waiting-$m.png --script \
    '[{"js":"Telephony.dial(\"+49 30 1234567\"); Telephony.simulateRemoteAnswer(); Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\")"},{"wait":900}]'
done
build/bin/tessera-shot $C --dark --after-ms 300 --out /tmp/unused.png --script \
  '[{"js":"Telephony.simulateIncomingCall(\"+49 151 5550123\", \"Maya Lindqvist\")"},{"wait":900},{"drag":{"from":[60,790],"to":[190,790],"ms":300,"release":false}},{"shot":"modules/services/screens/telephony-slide-mid.png"}]'
```
