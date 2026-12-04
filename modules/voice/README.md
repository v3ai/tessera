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

To be filled in by the engine work: the speech libraries and models chosen, their licences, sizes
and measured speed on the FP4, and how they are packaged.

## Tests

`tests/tst_voiceengine.qml`: the mock backend's listen / partial / final / cancel / wake / speak
contract that the assistant relies on.
