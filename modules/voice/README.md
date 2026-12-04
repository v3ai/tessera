# voice: Vera, the voice assistant

Ask the phone to do things by voice: hold the power button, or say "Hey Vera". Everything runs
on the phone: speech recognition, the wake phrase and the spoken replies. Nothing is sent to a
server.

Status: in development (Vera 0.7). `src/voiceengine.*` is the speech API (engine work); `qml/` and
`src/voiceintents.*`, `src/voiceactions.*` are the assistant: overlay, language, actions.

Writes: voiceOpen (open; closing is allowed everywhere); doNotDisturb, darkMode, lowPowerMode (voice toggles, as Control Center); launchOrigin, launchingAppId right before AppModel.launch (via `ShellState.beginLaunch`) when Vera opens an app (never while locked: she asks to unlock first); `PowerLayer` holds one idle inhibit while voiceOpen; Service properties (exactly these): Network.airplaneMode, wifiEnabled, cellularEnabled, hotspotEnabled; Bluetooth.enabled; Display.brightness, nightShift; Audio.volume, muted, silentMode; Flashlight.on; calls Audio.volumeUp/volumeDown, Media.playPause/next/previous, Telephony.dial/sendSms, AppModel.launch/launchWithUrl; never write `Wallpaper.dim`/`zoom` or `Backdrops.wallpaper.*`

## Public components

- `VoiceOverlay` (QML, `objectName: "voiceOverlay"`): the shell's slot "voice" (z 45). Orb (`veraOrb`, the
  mic button `veraMic`), live transcript (`veraTranscript`), reply card (`veraCard`, `veraReply`, `veraNote`)
  with buttons `veraOffer` (search the web), `veraYes` / `veraNo` (confirm), `veraUnlock`, `veraSettings`, `veraSnooze`, `veraDismiss` (Stop), the hint `veraHint`; outside tap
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

- Hold the power button (`voice.pressPower`, default on): `PowerLayer` asks `Registry.object("Vera").handlesPowerButton`
  and starts her (`open("button")`). The power menu moves to holding power and volume up together
  (`HardwareKeys.powerVolumeUpLongPress`, also when volume up is added after the long press fired). The long
  press opens the power menu instead whenever Vera cannot take it: the setting is off, the speech engine is
  unavailable, a call is active, the phone is locked with `voice.whenLocked` off, and **while Vera is already
  up in any state (listening, answering, error)**: so power off and emergency stay reachable. A
  button-started overlay says "Hold power and volume up to power off". If no result comes 12 s after
  listening began, a watchdog cancels the engine and shows an error card.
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

Compound requests ("turn off Bluetooth and then turn on Wi-Fi") run in order, at most three parts, with one
combined answer, when every part is a known request; otherwise only the first part is done and she says so.
On/off/cancel words belong to their own clause. Durations ("an hour and a half") and message bodies are never split.

Confirmations: every text is read back ("Text Mom: ... Send it?") and sent only after "yes" or the Yes button; a
call to a contact matched loosely (score below 0.94, "Mike" for "Mika Lee") asks "Call Mika Lee?"; several close
contacts or apps ask "Which one: A or B?". Emergency numbers are dialed at once, without a SIM, locked or not.

Locked phone (when `voice.whenLocked` is on): time, date, timers, alarms, toggles, volume, brightness,
battery, media controls and help work. Everything that opens an app (apps, camera, web, weather, Settings,
Music), calls to contacts and texts park the request and ask to unlock. The parked request is forgotten when the
card closes, on a new request, when the screen turns off, or after 30 s; it resumes only when the unlock follows
a tap on Unlock, and then calls and texts are confirmed first, never done directly.

Timers and alarms are Vera's own (the Clock app has no outside entry point; docs/core-requests/voice.md). An alarm
always rings with a looped tone (pw-play, paplay or aplay) and vibration, whatever `voice.speakReplies` says; a
timer follows the ringer (silent mode: screen and vibration). The overlay is the alarm screen (Snooze 9 min /
Stop), keeps the screen awake, rings until stopped or for 5 min and then leaves a "Missed alarm" notification.
A call defers the ring until it ends. After a restart, entries that came due ring at once with "missed" wording
(up to 2 h late) or become a notification. Limitation: they run in the shell process and do not wake a suspended
phone; the card says so.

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
- `tests/tst_voiceactions.cpp`: contacts, app matching, timers and alarms, `voice.timers` persistence and overdue entries.
- `tests/tst_vera.qml`: full flows against the mock engine and mock services (power long press, "Hey
  Vera", follow-ups, locked rules, errors, reduce motion).

## Screenshots

`screens/vera-listening.png`, `vera-reply.png`, `vera-dark.png`.
