// KeySounds - low-latency key clicks (original sounds in assets/sounds, made by
// tools/gen-clicks.py). Loaded by Keyboard only when clicks are on and the session is
// not mocked, so tests and screenshots never open an audio device.
import QtQuick
import QtMultimedia

QtObject {
    readonly property SoundEffect letter: SoundEffect { source: "assets/sounds/letter.wav"; volume: 0.5 }
    readonly property SoundEffect del: SoundEffect { source: "assets/sounds/delete.wav"; volume: 0.5 }
    readonly property SoundEffect modifier: SoundEffect { source: "assets/sounds/modifier.wav"; volume: 0.5 }

    function play(kind: var): void {
        var s = kind === "delete" ? del : kind === "modifier" ? modifier : letter
        if (s.status === SoundEffect.Ready)
            s.play()
    }
}
