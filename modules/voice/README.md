# voice: Vera, the voice assistant

Ask the phone to do things by voice: hold the power button, or say "Hey Vera". Everything runs
on the phone: speech recognition, the wake phrase and the spoken replies. Nothing is sent to a
server.

Status: in development (Vera 0.7). `src/voiceengine.*` is the speech API (engine work); `qml/` and
`src/voiceintents.*`, `src/voiceactions.*` are the assistant: overlay, language, actions.

Writes: voiceOpen (open; closing is allowed everywhere); doNotDisturb, darkMode, lowPowerMode (voice toggles, as Control Center); launchOrigin, launchingAppId right before AppModel.launch (via `ShellState.beginLaunch`) when Vera opens an app; Service properties (exactly these): Network.airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled; Bluetooth.enabled; Display.brightness, nightShift; Audio.volume, muted, silentMode; Flashlight.on; calls Audio.volumeUp/volumeDown, Media.playPause/next/previous, Telephony.dial/sendSms, AppModel.launch/launchWithUrl; never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`

## Public components

- `VoiceOverlay` (QML, `objectName: "voiceOverlay"`): the shell's slot "voice" (z 45). Orb (`veraOrb`, the
  mic button `veraMic`), live transcript (`veraTranscript`), reply card (`veraCard`, `veraReply`, `veraNote`)
  with buttons `veraOffer` (search the web), `veraUnlock`, `veraSettings`, `veraDismiss`; outside tap
  (`veraOutside`) or a swipe down closes, the bottom 24 pt stay free for the home gesture.
  `controller` is the `VeraController` (`veraController`): `open(source)`, `close(keepSpeech)`, `micTapped()`,
  `run(intent)`, properties `phase` ("idle" | "listening" | "thinking" | "reply" | "error"), `transcript`, `reply`,
  `lastReply`, `followUp`, `handlesPowerButton`. It registers itself as `Registry.object("Vera")`.
- `VoiceEngine` (C++ singleton, `src/voiceengine.h`): microphone, wake phrase, speech to text,
  text to speech. Backends: `mock` (TESSERA_MOCK and tests: `mockUtterance()`, `mockWakeWord()`),
  `none` (no models or microphone: `available` false, `errorString` says why), real engines (see
  "Engine").
- `VoiceIntents` (C++ singleton): `parse(text)` -> intent map, `parseAnswer(kind, text)`, `normalize`,
  `similarity`, `bestMatch`. Pure text, no services.
- `VoiceActions` (C++ singleton): `resolveApp`, `findContacts`, `splitRecipient`, timers and alarms
  (`addTimer`, `secondsUntil`, `cancelAll`, `fired`).

## How Vera is started

- Hold the power button (`voice.pressPower`, default on): `HardwareKeys.powerLongPress` starts Vera. The
  power menu moves to holding power and volume up together (`HardwareKeys.powerVolumeUpLongPress`). With
  the setting off, a long press opens the power menu as before. While the speech engine is unavailable
  (`VoiceEngine.available` false) the long press keeps opening the power menu, so power off and emergency
  stay reachable.
- "Hey Vera" (`voice.wakeWord`, default on): the shell sets `VoiceEngine.wakeWordEnabled` to the setting and
  screen on and setup done and no call, and (while locked) `voice.whenLocked`.
- Tap the orb to ask again; tap outside, swipe down, or the home gesture to close. Opening another panel
  (Control Center, notifications, switcher, power menu), a call or the screen turning off closes Vera.

## What Vera understands (English)

Fillers ("hey Vera, could you please ..."), spoken numbers ("twenty five minutes") and common speech-to-text
slips ("blue tooth", "wi fi", "flash light", "turn of") are handled; app and contact names are matched
fuzzily ("calender", "fone").

| Say | Does |
|-----|------|
| open / launch / go to <app> | opens the app (fuzzy name) |
| call / phone <contact or number>; text / message <contact> [saying ...]; tell <contact> ...; let <contact> know ... | `Telephony.dial` / `Telephony.sendSms` for contacts of the shared address book; asks "Who should I call?" / "What should it say?" when missing |
| set a timer for 5 minutes / an hour and a half; cancel the timer; how long is left | Vera's own timers (saved in `voice.timers`; the Clock app has no outside entry point, so they are not listed there) |
| set an alarm for 7:30 am / half past six / wake me up in 8 hours; cancel my alarm | the same, an alarm rings at the clock time |
| turn on / off Wi-Fi, Bluetooth, flashlight, Do Not Disturb, Airplane Mode, Low Power Mode, dark mode, mobile data, hotspot, silent mode, Night Shift; toggle X; is X on | service / ShellState switches |
| volume / brightness up, down, to N percent, max, mute, unmute | `Audio`, `Display` |
| what time is it, what's the date, what day is it, battery level | answers from the clock and `Battery` |
| weather | opens the Weather app (no forecast service yet) |
| take a photo / selfie | opens Camera |
| play, pause, next, previous | `Media` (MPRIS); with no player, opens Music |
| search the web for X / look up X / google X | opens the browser with a search URL |
| what can you do | a short list |
| anything else | "I can't do that yet" with a button and a spoken offer to search the web |

Locked phone (when `voice.whenLocked` is on): time, date, timers, alarms, toggles, volume, brightness,
battery, media controls and help work. Opening apps, calls to contacts, texts, the camera, the web and
weather ask to unlock first; after the unlock Vera continues by herself (within 90 s). Emergency numbers can be
dialed locked.

Replies are text on the card and spoken (`VoiceEngine.speak`) according to `voice.speakReplies`: "always",
"silent" (default: not while `Audio.silentMode`) or "never".

## Engine

To be filled in by the engine work: the speech libraries and models chosen, their licences, sizes
and measured speed on the FP4, and how they are packaged.

## Tests

- `tests/tst_voiceengine.qml`: the mock backend's listen / partial / final / cancel / wake / speak
  contract that the assistant relies on.
- `tests/tst_voiceintents.cpp`: ~190 phrasings (fillers, spoken numbers, speech slips, negatives), follow-up
  answers and fuzzy matching.
- `tests/tst_voiceactions.cpp`: contacts, app matching, timers and alarms.
- `tests/tst_vera.qml`: full flows against the mock engine and mock services (power long press, "Hey
  Vera", follow-ups, locked rules, errors, reduce motion).

## Screenshots

`screens/vera-listening.png`, `vera-reply.png`, `vera-dark.png`.
