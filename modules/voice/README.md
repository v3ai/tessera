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
- `VoiceEngine` (C++ singleton, `src/voiceengine.h`, also `Registry.object("VoiceEngine")` for modules
  that must not import voice: the keyboard's dictation microphone): microphone, wake phrase, speech to text,
  text to speech. Backends: `mock` (TESSERA_MOCK and tests: `mockUtterance()`, `mockWakeWord()`),
  `none` (no models or microphone: `available` false, `errorString` says why), real engines (see
  "Engine").
- `VoiceIntents` (C++ singleton): `parse(text)` -> intent map, `parseAnswer(kind, text)`, `normalize`,
  `similarity`, `bestMatch`. Pure text, no services.
- `VoiceActions` (C++ singleton): `resolveApp`, `findContacts`, `splitRecipient`, timers and alarms
  (`addTimer`, `secondsUntil`, `cancelAll`, `fired`).

## How Vera is started

Only when Settings > Vera > Voice Assistant (`voice.enabled`) is on. It is off by default: then nothing listens,
the long power press opens the power menu, and the rest of this section does not apply.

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
always rings with a looped generated tone played in-process (Qt Multimedia `QAudioSink`, no external player; if the audio output fails the haptics and the screen carry on and it retries once a second) and vibration, whatever `voice.speakReplies` says; a
timer follows the ringer (silent mode: screen and vibration). The overlay is the alarm screen (Snooze 9 min /
Stop), keeps the screen awake, rings until stopped or for 5 min and then leaves a "Missed alarm" notification.
A call defers the ring until it ends. After a restart, entries that came due ring at once with "missed" wording
(up to 2 h late) or become a notification. Cancelling alarms or timers by voice needs an unlocked phone (stopping one that is ringing is always possible).
Suspend: while anything is due within 12 h Vera holds a logind `sleep` *block* inhibitor, so the phone does not
suspend and the alarm rings on time (battery cost: the phone stays awake until then; the card says so). Without
it (further away, or the inhibitor refused) the monotonic timer would stand still in suspend, so on screen on and on
logind `PrepareForSleep(false)` she re-reads the wall clock and rings what is due. A real wake from suspend needs
the RTC wake alarm (`/sys/class/rtc/rtc0/wakealarm`), which is root-only: see docs/core-requests/voice.md.

Replies are text on the card and spoken (`VoiceEngine.speak`) according to `voice.speakReplies`: "always",
"silent" (default: not while `Audio.silentMode`) or "never".

## Engine

Backend `sherpa-onnx` (`VoiceEngine::backend`): one worker thread (`EngineWorker`,
`src/engineworker.*`) owns the microphone, the recogniser, the wake phrase spotter and the voice;
the GUI thread never runs inference. `VoiceEngine` (public API unchanged) forwards calls to it with
queued invocations and turns its results into the properties and signals. Without the speech
library or the models the backend is `none`, `available` false and `errorString` says what is
missing (the check is a file lookup: the shell does not map onnxruntime at start). Mock mode
(`TESSERA_MOCK`, tests) is untouched.

### Stack and licences

| Part | Choice | Licence | Size (installed) |
| --- | --- | --- | --- |
| Library | [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 2.0.3 C API, loaded with dlopen (`enginesherpa.*`), on Ubuntu's `onnxruntime` | Apache-2.0 / MIT | 6 MB |
| Speech to text | icefall streaming zipformer, LibriSpeech, int8 ([model](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-en-2023-06-26)) | Apache-2.0 (model card) | 73 MB |
| Wake phrase "hey vera" | 3.3M-parameter streaming zipformer keyword spotter, open vocabulary (the phrase is a token list, no training) ([model](https://github.com/k2-fsa/sherpa-onnx/releases/tag/kws-models)) | Apache-2.0 (model card). Caveat: trained on GigaSpeech, whose audio is licensed for non-commercial research | 6 MB |
| Voice | piper "ljspeech medium" VITS, int8 ([voices](https://huggingface.co/rhasspy/piper-voices)) | LJ Speech: public domain | 19 MB |
| Phonemes for the voice | espeak-ng (Ubuntu package, dlopen, `enginephonemizer.*`) | GPL-3.0 (separate library) | n/a |

Models live in `/usr/share/tessera/voice/{asr-*,kws-*,tts-*}/` (`TESSERA_VOICE_MODELS` overrides the
directory; the first directory with the prefix wins, files are found by pattern, so another
transducer model can be dropped in). Sources, sha512 sums and per-model licence notes:
`packaging/deb/tessera-voice-models/` (`LICENSE-models.txt`). Total download/installed about
110 MB / 99 MB.

Rejected (all checked): openWakeWord (pretrained models CC BY-NC-SA), Kroko streaming ASR
(custom licence), piper voices trained on RyanSpeech (CC BY-NC-SA) or Lessac/Blizzard data,
whisper.cpp (it is packaged, but it is not streaming: no partial results, 30 s windows),
Vosk (Apache-2.0, streaming; no keyword spotting,
a grammar-restricted recogniser as wake detector costs several times more CPU than the 3 M spotter, and
no TTS), the 20 M streaming zipformer (43 MB smaller but dropped the first words of utterances on
the LibriSpeech test files; `asr-*` can hold it), Silero VAD (end of speech is decided from energy
plus the recogniser's text, see below; no extra model). Ubuntu has `onnxruntime` and
`espeak-ng` but not sherpa-onnx, hence `packaging/deb/sherpa-onnx`.

### Behaviour

- Microphone: `QAudioSource` (Qt Multimedia, PipeWire through the GStreamer/PulseAudio
  backend), 16 kHz mono 16 bit when the device offers it, else its own format converted
  (`audioutil.*`: downmix, windowed-sinc resampler, 40 ms blocks). It is open only while the wake
  detector runs (`wakeWordActive`) or a listen is on, and closed at once otherwise, and while
  speaking.
- Microphone discovery (`audiodevices.*`): `VoiceEngine` lists inputs in the GUI thread
  (`QMediaDevices`: `audioInputs()`, `defaultAudioInput()`, `audioInputsChanged`; the worker
  thread's list can stay empty) and hands the chosen input to the worker as a value. Choice: the
  default input unless it is a `*.monitor`; else the first non-monitor input whose id or
  description looks like a microphone; else the first non-monitor; else the first. A change
  (hotplug, new default) reopens the microphone at once, without waiting for the 1/2/5/30 s
  backoff. Errors are separate: "The audio system is not reachable" (no PipeWire/PulseAudio socket
  in `XDG_RUNTIME_DIR`; when `/run/user/<uid>` has one, `PULSE_SERVER` is pointed there), "no input
  device is listed", "The microphone "X" could not be opened (why)". Debug with
  `journalctl -b | grep tessera.voice.audio`: environment, every input (id, description,
  isDefault, preferred format), the chosen one. Info level is on by default for that category.
  Qt's audio backend: `QT_AUDIO_BACKEND=pipewire` selects the native PipeWire backend (Qt 6.10+,
  falls back to the default with a warning if unavailable); the default goes through the
  PulseAudio API (pipewire-pulse). `QT_MEDIA_BACKEND=ffmpeg|gstreamer` picks the media plugin.
  Try the other one by setting the variable in `/etc/tessera/session.conf` when no input is listed.
- Wake phrase: runs only while `wakeWordActive`, 1 thread, nice +5. On a hit the engine knows where
  the phrase ended in a 10 s ring of recent audio (`AudioRing`), so `startListening("wake")`
  recognises "hey vera, open the camera" said in one breath; leftover "vera" words at the start are
  dropped. Tune with `TESSERA_VOICE_KWS_THRESHOLD` (default 0.15) and `TESSERA_VOICE_KWS_SCORE` (2.5), or by
  editing `keywords.txt` (sentencepiece tokens of the model's `bpe.model`, one line per
  pronunciation).
- Listen: streaming recogniser, `partialResult()` as words arrive (lower case), end of
  utterance by `Endpointer` (`engineendpoint.*`): 0.8 s of silence after speech (energy against an adaptive noise
  floor, or the text still changing), at most 8 s, nothing within 5 s gives an empty final result, a
  steady noise with a stalled text ends after 2 s. `level` is 0..1 (dBFS, fast attack, slow release),
  at most 30 Hz.
- Speak: the text is phonemized (espeak-ng, clause by clause as piper does) and generated one
  sentence at a time on a helper thread; playback (`QAudioSink`) starts with the first sentence.
  `stopSpeaking()`/`cancel()` stop generation at the next sentence boundary.
- The recogniser and voice are loaded on a helper thread when the wake detector is switched on or
  the first listen starts, so the first reply does not wait for them.
- Errors (no microphone, models not loadable, device lost): state `error`, `errorString`,
  `errorOccurred`, then `idle`.
- Logging: category `tessera.voice` (warnings only by default; enable info with
  `QT_LOGGING_RULES=tessera.voice.info=true`): model load times, real-time factor of every listen
  (with the number of words), first-audio latency of every reply, the wake detector's CPU share
  every minute. What was heard or said is never logged, at any level (`tst_enginefix` and the smoke
  test check that); the journal must not keep transcripts.
- Privacy of audio: the last 3 s of microphone audio live in a ring buffer excluded from core
  dumps (`MADV_DONTDUMP`), wiped when the microphone is released and after the wake backlog was
  handed to the recogniser.
- Robustness: results carry the request number `VoiceEngine` gave, so a final result or "finished"
  of a cancelled request is dropped; a lost microphone (PipeWire restart) is reopened for the wake
  detector after 1 s, 2 s, 5 s, then every 30 s; shutdown joins the voice thread before the voice is
  destroyed; a speech library that is present but unusable (version, symbols) makes the engine
  `available` false with the reason, checked when the engine starts.
- `wakeWordAvailable` (read only): the models include a wake phrase model. False when the optional
  `tessera-voice-wake` package is not installed: `wakeWordActive` stays false and only the power
  button starts the assistant (the Settings page should show the wake phrase as unavailable).

### Measurements

Host: AMD Ryzen 9 7950X3D (heavily shared during the runs), x86_64, onnxruntime 1.28.2, release build.
Per second of audio, one thread unless noted.

| | Host | Estimated Fairphone 4 (2x A77 + 6x A55) |
| --- | --- | --- |
| Wake detector, continuous | 1.4-1.7 % of one core (CLI: RTF 0.010) | ~7 % of an A77 core, ~15-20 % of an A55 core (it runs at nice +5, normally on the little cores): ~25 mW |
| Streaming recognition, 2 threads | real-time factor 0.03-0.06 | ~0.15-0.3 on the A77s: a 3 s command is decoded as it is spoken |
| Voice, 2 threads | 0.2-0.3 s for a 1.4 s sentence (RTF ~0.17), first audio of a reply with the first sentence | RTF ~0.8, first audio after ~0.5-1.5 s (use the `low` piper voice if it is too slow) |
| Model load | KWS 0.3 s, recogniser 0.3-1.6 s, voice 1.1 s | x4-5, on a helper thread |
| Peak RSS, all three loaded | 288 MB (test process) | |

The phone factors come from single-thread benchmark ratios (Zen 4 ~4.5x an A77, ~12x an A55); nothing
could be measured on the phone from here: check the `tessera.voice` log lines on the device.
Recognition quality: the real LibriSpeech samples of the model are transcribed word for word; the
synthetic voice used in the smoke test is transcribed less well (it is not a real speaker), and the
wake phrase is heard in about 75 % of its renderings, with no false trigger on 23 s of read speech and on
confusable synthetic sentences. Real voices, accents and noise are the open risk.

### Packaging

`packaging/deb/sherpa-onnx` (the library, built against Ubuntu's onnxruntime),
`packaging/deb/tessera-voice-models` (the models, pinned sources) and `tessera-phone`
depending on both; `tessera` depends on Qt Multimedia and GStreamer. See `docs/OS-BASE.md`.

### Testing the real engine

The unit tests (`tst_engineaudio`: ring buffer, resampler, conversion, level, endpointing,
phrase splitting) need nothing. `tst_enginesmoke` runs only when the models are present
(skipped otherwise, no network): the voice speaks "Hey Vera, open the camera.", the wake detector
must fire on it and the recogniser must transcribe what follows; it also checks silence, other
speech, `stopListening()`, the 5 s no-speech result and measures the wake detector's CPU.

```sh
# models: the three directories of tessera-voice-models (see `packaging/deb/tessera-voice-models/sources` for the URLs)
export TESSERA_VOICE_MODELS=/path/to/voice-models
export TESSERA_SHERPA_LIB=/path/to/libsherpa-onnx-c-api.so      # when not in a library directory
export TESSERA_ESPEAK_LIB=/path/to/libespeak-ng.so.1 TESSERA_ESPEAK_DATA=/dir/containing/espeak-ng-data
build/tests/tessera_voice_tst_enginesmoke
```

## Tests

- `tests/tst_voiceengine.qml`: the mock backend's listen / partial / final / cancel / wake / speak
  contract that the assistant relies on.
- `tests/tst_engineaudio.cpp` and `tests/tst_enginesmoke.cpp`: the engine's audio, endpointing and
  text code with synthetic audio, and the real-engine smoke test (see "Engine").
- `tests/tst_voiceintents.cpp`: ~250 phrasings (fillers, spoken numbers, speech slips, negatives),
  compound requests, follow-up answers and fuzzy matching.
- `tests/tst_voiceactions.cpp`: contacts, app matching, timers and alarms, `voice.timers` persistence and overdue entries.
- `tests/tst_vera.qml`: full flows against the mock engine and mock services (power long press, "Hey
  Vera", follow-ups, confirmations, locked rules, alarms, errors, reduce motion).

## Screenshots

`screens/vera-listening.png`, `vera-reply.png`, `vera-dark.png`.
