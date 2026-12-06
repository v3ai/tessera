import QtQuick
import QtTest
import Tessera.Core
import Tessera.Voice

TestCase {
    name: "VoiceEngine"
    when: windowShown

    SignalSpy { id: finalSpy; target: VoiceEngine; signalName: "finalResult" }
    SignalSpy { id: partialSpy; target: VoiceEngine; signalName: "partialResult" }
    SignalSpy { id: wakeSpy; target: VoiceEngine; signalName: "wakeWordDetected" }
    SignalSpy { id: spokenSpy; target: VoiceEngine; signalName: "speakingFinished" }

    function init() {
        ShellState.reset()
        VoiceEngine.cancel()
        VoiceEngine.wakeWordEnabled = false
        finalSpy.clear(); partialSpy.clear(); wakeSpy.clear(); spokenSpy.clear()
    }
    function cleanup() {
        VoiceEngine.cancel()
        VoiceEngine.wakeWordEnabled = false
    }

    function test_registeredForOtherModules() {
        // The keyboard's microphone finds the engine here (no import of Tessera.Voice).
        compare(Registry.object("VoiceEngine"), VoiceEngine)
        verify(Registry.has("VoiceEngine"))
    }

    function test_mockBackendIsAvailable() {
        compare(VoiceEngine.backend, "mock")
        verify(VoiceEngine.available)
        compare(VoiceEngine.state, "idle")
    }

    // A listen hears the mock utterance word by word, then one final result.
    function test_utteranceStreamsWordsThenFinal() {
        VoiceEngine.mockUtterance("open the camera")
        VoiceEngine.startListening("button")
        compare(VoiceEngine.state, "listening")
        tryCompare(finalSpy, "count", 1, 2000)
        compare(finalSpy.signalArguments[0][0], "open the camera")
        compare(partialSpy.count, 3)
        compare(VoiceEngine.partialText, "open the camera")
        compare(VoiceEngine.state, "idle")
        compare(VoiceEngine.level, 0)
    }

    // Ending early gives what was heard so far; nothing said gives an empty result.
    function test_stopListeningEndsWithWhatWasHeard() {
        VoiceEngine.startListening("tap")
        VoiceEngine.stopListening()
        compare(finalSpy.count, 1)
        compare(finalSpy.signalArguments[0][0], "")
    }

    function test_cancelGivesNoResult() {
        VoiceEngine.mockUtterance("call mom")
        VoiceEngine.startListening("button")
        VoiceEngine.cancel()
        wait(300)
        compare(finalSpy.count, 0)
        compare(VoiceEngine.state, "idle")
    }

    // The wake phrase is only heard while the detector runs (enabled and idle).
    function test_wakeWordOnlyWhileActive() {
        VoiceEngine.mockWakeWord()
        compare(wakeSpy.count, 0)
        VoiceEngine.wakeWordEnabled = true
        verify(VoiceEngine.wakeWordActive)
        VoiceEngine.mockWakeWord()
        compare(wakeSpy.count, 1)
        VoiceEngine.startListening("wake")
        verify(!VoiceEngine.wakeWordActive)
        VoiceEngine.mockWakeWord()
        compare(wakeSpy.count, 1)
    }

    function test_speakFinishes() {
        const n = VoiceEngine.spokenCount()
        VoiceEngine.speak("It is ten thirty")
        compare(VoiceEngine.state, "speaking")
        tryCompare(spokenSpy, "count", 1, 2000)
        compare(VoiceEngine.state, "idle")
        compare(VoiceEngine.spokenCount(), n + 1)
        compare(VoiceEngine.lastSpoken(), "It is ten thirty")
    }

    // The mock can pretend there is no engine (assistant tests), and back.
    function test_mockSetAvailable() {
        VoiceEngine.wakeWordEnabled = true
        verify(VoiceEngine.wakeWordActive)
        VoiceEngine.mockUtterance("call mom")
        VoiceEngine.startListening("button")
        compare(VoiceEngine.state, "listening")
        VoiceEngine.mockSetAvailable(false, "No speech engine")
        verify(!VoiceEngine.available)
        compare(VoiceEngine.errorString, "No speech engine")
        compare(VoiceEngine.state, "idle")
        verify(!VoiceEngine.wakeWordActive)
        VoiceEngine.startListening("button")
        compare(VoiceEngine.state, "idle")
        VoiceEngine.mockSetAvailable(true)
        verify(VoiceEngine.available)
        compare(VoiceEngine.errorString, "")
        verify(VoiceEngine.wakeWordActive)
    }
}
