# Tessera.Services (services)

Facades over system services. Every facade has `backend` ("mock" now) and mock values in TESSERA_MOCK=1.

Status: real backends + mocks + tests for Battery (UPower), Network (NetworkManager), Bluetooth (BlueZ), Audio (wpctl/pactl), Display (sysfs/logind), Rotation (iio-sensor-proxy), Media (MPRIS), Flashlight and a complete Telephony (ModemManager backend + mock, call and SMS models, call overlay). Authentication: PasscodeAuth (PAM), the setuid tessera-chauthtok helper, FaceAuth (policy + mock + engine client), AuthService (`org.tessera.Auth1`) and the optional tessera-faced face engine (docs/specs/biometrics.md SV-1 to SV-5); NetworkTime sets the clock from the cellular network. The call overlay is not mounted in the shell yet (`docs/core-requests/services.md`, section 1).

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
  - proximitySensor, proximityNear, blankedByProximity; simulateProximity(near) (mock). C++: holdProximity(bool) keeps the sensor claimed outside calls (FaceAuth while the lock screen is on); readings blank the panel only during calls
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
- **PasscodeAuth** (C++ singleton; docs/specs/biometrics.md 3.6, part B; Registry "PasscodeAuth")
  - The lock code is the Unix account password, checked through PAM service `tessera` on a worker thread (`PAM_DISALLOW_NULL_AUTHTOK`, a no-op `PAM_FAIL_DELAY`: Tessera applies its own delays)
  - backend ("pam" | "mock" | "unavailable"), passcodeSet (writable), passcodeEnabled, unavailable, degraded, legacyRecord, kind ("digits" | "custom"), digits (4 | 6), formatKnown, variableLength, busy, failedAttempts, lockedOut, lockoutRemaining (s), lockoutScale (test hook), mockCode
  - verify(code) -> verified(ok); changeCode(old, new, kind) -> changeFinished(ok, error) with error "" | "wrongOld" | "delayed" | "invalidNew" | "rejected" | "helperMissing" | "system" | "busy"; learnFormat(code), setSessionFormat(kind, length), clearFormat(), reset(); static lockoutSecondsFor(n) (0, 0, 0, 0, 60, 300, 900, 900, 3600 ...)
  - Delays and the failure count live in `$XDG_STATE_HOME/tessera/auth-state.json` (0600, dir 0700) on CLOCK_BOOTTIME + boot id: a restart in the same boot keeps the remaining delay, a new boot imposes the full step again. The wall clock is never used
  - Settings keys (settings.json): `passcodeFormat` = `{kind, length, learned}` (never the code), `passcodeEnabled` (migrated once from lockscreen.conf `[lock] passcode`; `[state]` moves to auth-state.json)
  - Mock: code `123456` in memory; `TESSERA_MOCK_PASSCODE=1` turns it on
- **tessera-chauthtok** (setuid helper, `helpers/tessera-chauthtok.c`, about 200 lines of C)
  - Built to `build/bin/tessera-chauthtok`, installed to `<libexecdir>/tessera/`; packaging sets the setuid bit (`chmod 4755`, abuild `options="suid"`) and ships `/etc/pam.d/tessera-passwd`
  - Reads `old\0new\0` from stdin (at most 130 bytes, each field at most 64), refuses arguments, a tty on stdin and uid 0; clears the environment, ignores job-control signals, mlocks and wipes the secrets; changes only the calling uid's password through PAM service `tessera-passwd`
  - Exit codes: 0 changed, 2 wrong old code (after a 2 s delay), 3 new code refused (not 4..32 digits, or PAM refused it), 4 system error, 5 bad usage
  - The code is the account password, so it is also what you type to log in on the text console, for sudo and for SSH password logins. `tessera-passwd` has only `pam_unix minlen=4` (no pwquality, cracklib, passwdqc or obscure), so 4-digit codes pass; plain `passwd` goes through the system stack, which may refuse them
  - Tests run the real libpam with the shipped `packaging/pam.d/tessera` and `tessera-passwd`, only `pam_unix.so` swapped for `pam_tessera_test.so` (`tests/pam/`, a password file instead of /etc/shadow, the same refusals as pam_unix: empty, unchanged, shorter than `minlen`). CMake writes them to `build/modules/services/test-pam/<test>/pam.d/` and builds a non-setuid `tessera-chauthtok-<test>` that loads them with `pam_start_confdir`; `PasscodeAuth::setPamConfDirForTesting(dir)` does the same for the verify path (Linux-PAM 1.4 or later, else those cases skip)
- **FaceAuth** (C++ singleton; 3.5, 5; Registry "FaceAuth")
  - backend ("mock" | "engine" | "unavailable"), available, enrolled, needsReenrol, enabled / requireBlink / openOnMatch (settings.json `faceUnlock`), passcodeRequired, requireReason ("" | "boot" | "idle" | "passcodeAge" | "faceFailures" | "lockdown" | "settings" | "model" | "lockout"), allowed, state (FaceIdle, FaceScanning, FaceAwaitingBlink, FaceMatched, FaceFailed, FaceNoFace, FaceTooDark, FaceCameraBusy, FaceError), scanning, matched, failedAttempts, scanReason
  - scan(reason) ("wake" | "event" | "tap" | "pad"; returns whether one started), cancel(), notePasscodeUnlock(), noteUnlock(method), requirePasscode(reason), refresh(); signal scanFinished(result) with the engine's result names
  - Starts the automatic scan itself when the screen turns on while locked (one per wake; "event" after `ShellState.requestWake(reason)`), cancels on screen off, unlock, a call and the power menu (which also forces "lockdown"). An unlock without a note is inferred (matched -> face, passcode set -> passcode)
  - SV-5: while the locked screen is on and face unlock is set up, `Display.holdProximity(true)` keeps the proximity sensor claimed; a wake scan is skipped while it reads near, an automatic scan is cancelled when it turns near
  - Engine: Prepare() on lock, Release() 30 s after an unlock, AddAdaptive(id) after a passcode unlock within 10 s of a failed scan
  - Mock hooks: mockEnrolled, mockAvailable, mockResult ("match" | "nomatch" | "noface" | "dark" | "busy" | "hang"), mockLatencyMs (600), mockState (state name or number), mockRequireReason, setClockForTesting(ms, bootId), resetForTesting(). `TESSERA_MOCK_FACE=1`: enrolled, enabled, policy satisfied, and the mock passcode on (face needs one)
- **AuthService** (C++ singleton; QML `AuthService.start()`, `onBus`) exports `org.tessera.Auth1` at `/org/tessera/Auth1` on the session bus, exactly as spec 3.3 lists it:
  - GetState() -> a{sv}; VerifyPasscode(s) -> (b ok, s token, i retryAfter); ChangePasscode(s old, s new, s kind) -> (b ok, s error); SetPasscodeEnabled(s token, b); SetFaceOptions(s token, a{sv}); ResetFace(s token); EnrolBegin(s token) -> u; EnrolNextScan(u), EnrolCancel(u), EnrolCommit(u); signals StateChanged(a{sv}) (broadcast), EnrolProgress(u, u, ay, s, (dddd)), EnrolPreview(u, ay), EnrolFinished(u, b, s) (unicast to the session owner)
  - Extension (SV-4): EnrolBeginAlternate(s token) -> u enrols an alternate appearance next to the first one
  - Errors: `org.tessera.Auth1.Error.Locked` (every method while locked), `.NotAuthorized` (missing, expired, foreign token; not the session owner), `.NotAllowed` (enabling face without passcode or enrolment, unknown option, alternate without enrolment), `.Unavailable`, `.Busy` (an enrolment runs)
  - Tokens: 128-bit random hex, bound to the caller's unique name, valid 300 s, revoked on lock and when the caller leaves the bus. Without a token SetFaceOptions accepts only `enabled: false` and `requireBlink: true`
  - Registered by start() outside mock mode in the compositor process (FaceAuth calls it); the engine accepts only the Auth1 owner, so FaceAuth talks to it over the same connection
- **NetworkTime** (C++ singleton; Registry "NetworkTime"; created by Telephony outside mock mode): system clock from the cellular network time, see "Network time" below
  - backend ("mock" | "modem" | "none"), networkTime, lastResult ("" | "set" | "inSync" | "ntp" | "denied" | "error" | "invalid"), lastOffsetSeconds; refresh(); mock: simulateNetworkTime(iso, ntpSynchronized) returns the decision; signal timeSet(utc)

## Face unlock engine: tessera-faced (SV-3)

`modules/services/faced/`: `facecore.*` (matching, 2-of-3 rule, pose and coverage ring, guidance, blink detector, scan state machine, template file; no OpenCV) and `faceengine.*` (the `org.tessera.FaceEngine1` object) form the static library `tessera_facecore`, built and tested everywhere. The daemon adds `camera_libcamera.*` (libcamera front camera; the libcamera CameraManager is created once per daemon life, on the first probe, because starting it enumerates and logs every sensor; the camera itself is open only while a scan or enrolment scan streams), `model_opencv.*` (YuNet + SFace through OpenCV objdetect, pinned to CPUs 6-7, 2 threads) and `main.cpp`; it is built only when `find_package(OpenCV 4.8 COMPONENTS core imgproc dnn objdetect)` and `pkg_check_modules(libcamera)` succeed (pmOS: `opencv-dev libcamera-dev`).

- Install: `<libexecdir>/tessera/tessera-faced`, D-Bus activation file `<datadir>/dbus-1/services/org.tessera.FaceEngine1.service`, models in `<datadir>/tessera/face/` (or `TESSERA_FACE_MODELS`); `faced/fetch-models.sh [dir]` downloads and sha256-checks them for development
- `tessera-faced --self-test`: camera id, model, rotation, location, stream format, the turn applied to frames, the exposure controls offered and how auto exposure settled, time to first frame, mean luma before / after lifting, frames with a face upright vs. turned upside down, detector and recogniser ms per frame; exit 3 "no front camera", 2 models missing, 4 camera would not start; writes no file
- Frames (`faced/frameprep.*`, in `tessera_facecore`): the camera delivers them as captured; the engine's worker turns them upright and lifts dark ones before detection, matching and the preview. Orientation is libcamera's: `properties::Rotation` / `CameraConfiguration::orientation` is the **counter-clockwise** turn that makes the image upright (EXIF meaning; `Rotate90` = EXIF 8). The FP4 front imx576 reports 90 (DT `rotation = <90>`), so its frames get a quarter turn counter-clockwise; applying the angle clockwise is what showed the face preview upside down. Lifting: frames with mean luma under 90 get a percentile stretch (gain at most 4x) and a gamma towards mean 110; the scan / guidance logic judges the lifted luma unless the camera's own mean is under 15 (then `tooDark` / `dark`). The preview is the centre square of that frame, mirrored once in the engine; receivers show it as is
- Camera start: requests `orientation = Rotate0` (the pipeline flips what it can, the rest is reported back), turns on `AeEnable` / `ExposureTimeMode` / `AnalogueGainMode` auto where offered (at start and on the first requests), allows 33-66 ms frames where `FrameDurationLimits` is offered, and drops frames until auto exposure settles (2 frames always, then `AeState` converged, exposure x gain steady for 3 frames, or 500 ms). Logged at info: camera id, model, location, rotation, turn, format, controls, and the settled exposure; enrolment start logs the camera info and its first frame's size and luma
- Config `~/.config/tessera/faced.conf`: `[camera] id=`, `rotation=` (the counter-clockwise turn for the delivered frames; default: what libcamera reports), `[match] threshold=` (0.40..0.70, default 0.50); `TESSERA_FACE_DEBUG=1` logs scores (never vectors)
- Templates: `$XDG_DATA_HOME/tessera/face/templates.json`, 0600 in a 0700 dir, vectors only (base64 float32); refused when not 0600 or not owned by the user; another model's sha256 -> `needsReenrol`; files without `"frames": "upright"` (made from the upside-down frames before the orientation fix) -> `needsReenrol`. Up to 22 templates per appearance set (2 scans x 3 centre + 8 directions), 6 adaptive templates (FIFO, each at least 0.40 from an enrolled centre template)
- Only the owner of `org.tessera.Auth1` may call it (`org.tessera.FaceEngine1.Error.AccessDenied`); scan and enrolment signals are unicast to the caller, previews to `previewDest`. Idle exit after 300 s without models loaded
- Extensions to spec 3.4: `EnrolBeginAlternate(s previewDest) -> u`, `AddAdaptive(u scanId) -> b`, GetInfo key `alternate`. The scan option spelled `noFaceTimeoutMs` in the spec is `noFaceLimitMs` here: the spelled-out name contains a trademark that `legal.names` rejects
- Coverage ring (`ticks72`): byte i is 1 when mark i is lit; mark i covers head-turn angles [5i, 5i + 5) degrees, counter-clockwise from the user's right as seen on the mirrored preview (0 = turned right, 90 = up, 180 = left, 270 = down). Octant k = angles centred on 45k. `faceBox` is normalised (0..1) and mirrored like the preview. Guidance strings: `noFace`, `closer`, `farther`, `dark`, `level`, `oneFace`, `stall:<octant>`, `ok`, `scanComplete`, `inconsistent`

## Time zone (issue 11)

`TimeZoneWatcher` (C++ singleton; Registry "TimeZoneWatcher"; created by Telephony outside mock mode) follows the system zone while the shell runs: `org.freedesktop.timedate1` `PropertiesChanged(Timezone)`, and a watch on `/etc/localtime` as a fallback. On a change it sets `TZ=":<zone>"` and calls `tzset()` (shell-launched apps inherit it), calls `Date.timeZoneUpdated()` in every QML engine that has a window, and calls `Clock.refresh()`. Apps that were already running are not told; they need their own watch (follow-up). `tst_timezonewatcher` covers it.

## Face unlock engine wake path (issue 14)

Locking the phone (every screen-off) only talks to `tessera-faced` when face unlock is turned on (`FaceAuth::wakeAction`): any D-Bus call activates the daemon. Not enabled: nothing is sent. Enabled with no info yet: `GetInfo`; enrolled: `Prepare`. `tst_facewake` counts the calls on a fake engine.

## Network time (device bug P2)

The phone's RTC reads 1970 and there may be no data at boot, so NTP cannot set the clock. `NetworkTime` asks every modem with `org.freedesktop.ModemManager1.Modem.Time` for `GetNetworkTime` (and listens to `NetworkTimeChanged`, `InterfacesAdded` and ModemManager starting later). When timedated's `NTPSynchronized` is false and the clock is at least 10 s off, it calls `org.freedesktop.timedate1.SetTime(usec, false, false)`; on `AutomaticTimeSyncEnabled` it switches NTP off, sets the time and switches NTP back on. Packaging must allow `org.freedesktop.timedate1.set-time` and `org.freedesktop.timedate1.set-ntp` for the active local session (polkit rule in `docs/core-requests/services.md`); a refusal is logged once.

## D-Bus signals (M1)

Every D-Bus signal in this module arrives in a `Q_SLOTS` member taking `const QDBusMessage &` (or no argument) and is connected through `DBusSignal::connect()`, which logs and records a failed connect. On the device QtDBus refused PropWatcher's typed slot (`qt.dbus.integration: Could not connect "org.freedesktop.DBus.Properties" to onPropertiesChanged(QString, QVariantMap, QStringList)`). Tests: `QVERIFY_DBUS_CONNECT` / `QVERIFY_NO_DBUS_CONNECT_FAILURES` in `tests/dbuscheck.h`; `tst_dbussignal` checks every production slot.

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
- Audio shells out to `wpctl` (falls back to `pactl`), coalescing volume writes to one call per 40 ms, and follows external changes through `pactl subscribe` (only sink and server events re-read the volume; stream, client and source traffic is ignored).
- Idle cost (`tst_idlewakeups`): the light sensor and the accelerometer are claimed only while the screen is on; `Media.position` ticks once a second at the track's whole seconds (re-synced every 5 s) and stands still while the screen is off; the brightness poll stops while the panel is dark. With the screen off no backend timer runs.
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
