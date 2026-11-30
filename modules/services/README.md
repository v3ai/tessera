# Tessera.Services (services)

Facades over system services. Every facade has `backend` ("mock" now) and mock values in TESSERA_MOCK=1.

Status: Network and Bluetooth are implemented (real backends + mocks + tests); the other facades are covered by their own work.

## Owner scope

The agent owning this module may edit only:

- `modules/services/**` (QML in `qml/`, C++ in `src/`, assets in `assets/`, tests in `tests/`, screenshots in `screens/`)
- `docs/core-requests/services.md` (requests for changes in core, the shell or other modules)

Shell slot: none; facades are C++ singletons.

## Public QML API (`import Tessera.Services`)

Keep these names stable; other modules, `shell/Main.qml` and tests use them. Adding API is fine.

- **Battery**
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
- **Telephony** (backend "mock" or "modemmanager"; details in `docs/core-requests/telephony.md`)
  - available, simPresent, simLocked, lockState ("none"|"pin"|"puk"|"blocked"), pinRetries, pukRetries, operatorName, signalStrength (0..1), signalBars (0..4), technology, roaming
  - callState ("idle"|"ringing"|"dialing"|"active"|"held"), calls (CallModel), currentNumber, currentName, callDuration, onHold, speaker, muted, callAudioAvailable
  - threads (ThreadModel), messages (MessageModel), unreadMessages, conversation(number)
  - dial, accept, hangup, hold, sendDtmf, setSpeaker, setMuted, unlockPin(pin, cb), unlockPuk(puk, newPin, cb), sendSms, deleteMessage, deleteThread, markThreadRead
  - signals incomingCall, callEnded, messageReceived, unlockFinished
  - mock only: simulateIncomingCall/RemoteAnswer/RemoteHangup/Sms/Signal/Sim, advanceClock, resetMock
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
- Screenshots committed to `modules/services/screens/` (light + dark where relevant), made with `tessera-shot` using the exact file names above (the Commands block below writes them)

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
```
