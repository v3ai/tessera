# voice: Vera, the voice assistant

Ask the phone to do things by voice: hold the power button, or say "Hey Vera". Everything runs
on the phone: speech recognition, the wake phrase and the spoken replies. Nothing is sent to a
server.

Status: in development (Vera 0.7). This module skeleton fixes the API between the speech engine
(`src/`, engine work) and the assistant (`qml/`: overlay, intents, actions).

## Public components

- `VoiceEngine` (C++ singleton, `src/voiceengine.h`): microphone, wake phrase, speech to text,
  text to speech. Backends: `mock` (TESSERA_MOCK and tests: `mockUtterance()`, `mockWakeWord()`),
  `none` (no models or microphone: `available` false, `errorString` says why), real engines (see
  "Engine").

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
| Library | [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 2.0.3 C API, loaded with dlopen (`enginesherpa.*`), on Alpine's `onnxruntime` | Apache-2.0 / MIT | 6 MB |
| Speech to text | icefall streaming zipformer, LibriSpeech, int8 ([model](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-en-2023-06-26)) | Apache-2.0 (model card) | 73 MB |
| Wake phrase "hey vera" | 3.3M-parameter streaming zipformer keyword spotter, open vocabulary (the phrase is a token list, no training) ([model](https://github.com/k2-fsa/sherpa-onnx/releases/tag/kws-models)) | Apache-2.0 (model card). Caveat: trained on GigaSpeech, whose audio is licensed for non-commercial research | 6 MB |
| Voice | piper "ljspeech medium" VITS, int8 ([voices](https://huggingface.co/rhasspy/piper-voices)) | LJ Speech: public domain | 19 MB |
| Phonemes for the voice | espeak-ng (Alpine package, dlopen, `enginephonemizer.*`) | GPL-3.0 (separate library) | n/a |

Models live in `/usr/share/tessera/voice/{asr-*,kws-*,tts-*}/` (`TESSERA_VOICE_MODELS` overrides the
directory; the first directory with the prefix wins, files are found by pattern, so another
transducer model can be dropped in). Sources, sha512 sums and per-model licence notes:
`packaging/pmos/tessera-voice-models/` (`LICENSE-models.txt`). Total download/installed about
110 MB / 99 MB.

Rejected (all checked): openWakeWord (pretrained models CC BY-NC-SA), Kroko streaming ASR
(custom licence), piper voices trained on RyanSpeech (CC BY-NC-SA) or Lessac/Blizzard data,
whisper.cpp (Alpine has it, but it is not streaming: no partial results, 30 s windows),
Vosk (Alpine has `vosk-api` and the small model, Apache-2.0, streaming; no keyword spotting,
a grammar-restricted recogniser as wake detector costs several times more CPU than the 3 M spotter, and
no TTS), the 20 M streaming zipformer (43 MB smaller but dropped the first words of utterances on
the LibriSpeech test files; `asr-*` can hold it), Silero VAD (end of speech is decided from energy
plus the recogniser's text, see below; no extra model). Alpine edge has `onnxruntime` 1.30,
`espeak-ng` 1.52, `vosk-api`, `whisper.cpp`, `piper-tts`/`piper-phonemize` (testing) but not
sherpa-onnx, hence `packaging/pmos/sherpa-onnx`.

### Behaviour

- Microphone: `QAudioSource` (Qt Multimedia, PipeWire through the GStreamer/PulseAudio
  backend), 16 kHz mono 16 bit when the device offers it, else its own format converted
  (`audioutil.*`: downmix, windowed-sinc resampler, 40 ms blocks). It is open only while the wake
  detector runs (`wakeWordActive`) or a listen is on, and closed at once otherwise, and while
  speaking.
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
- Logging category `tessera.voice` (info on): model load times, real-time factor of every listen,
  first-audio latency of every reply, the wake detector's CPU share every minute.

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

`packaging/pmos/sherpa-onnx` (the library, built against Alpine's onnxruntime),
`packaging/pmos/tessera-voice-models` (the models, pinned sources) and `postmarketos-ui-tessera`
depending on both; `tessera` depends on `qt6-qtmultimedia(-gstreamer)`. See `packaging/pmos/README.md`.

### Testing the real engine

The unit tests (`tst_engineaudio`: ring buffer, resampler, conversion, level, endpointing,
phrase splitting) need nothing. `tst_enginesmoke` runs only when the models are present
(skipped otherwise, no network): the voice speaks "Hey Vera, open the camera.", the wake detector
must fire on it and the recogniser must transcribe what follows; it also checks silence, other
speech, `stopListening()`, the 5 s no-speech result and measures the wake detector's CPU.

```sh
# models: the three directories of tessera-voice-models (see its APKBUILD for the URLs)
export TESSERA_VOICE_MODELS=/path/to/voice-models
export TESSERA_SHERPA_LIB=/path/to/libsherpa-onnx-c-api.so      # when not in a library directory
export TESSERA_ESPEAK_LIB=/path/to/libespeak-ng.so.1 TESSERA_ESPEAK_DATA=/dir/containing/espeak-ng-data
build/tests/tessera_voice_tst_enginesmoke
```

## Tests

`tests/tst_voiceengine.qml`: the mock backend's listen / partial / final / cancel / wake / speak
contract that the assistant relies on.
`tests/tst_engineaudio.cpp` and `tests/tst_enginesmoke.cpp`: the engine's audio, endpointing and
text code with synthetic audio, and the real-engine smoke test (see "Engine").
