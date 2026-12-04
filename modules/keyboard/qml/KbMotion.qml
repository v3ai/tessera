// KbMotion - keyboard motion tokens (docs/specs/keyboard.md 2.14). Local until core adds
// Motion.keyboard (docs/core-requests/keyboard.md).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // Panel slide: critically damped, slightly quicker than Motion.smooth.
    // The blur fading in once the panel has come to rest.
    readonly property var glass: ({ response: 0.2, dampingFraction: 1.0 })
    readonly property var present: ({ response: 0.38, dampingFraction: 1.0 })
    // Reduce motion: the panel fades in place instead of sliding. Not scaled by
    // Motion.timeScale on purpose (the fade *is* the reduced motion).
    readonly property int reducedFade: 150
    // Frames the panel is drawn off screen after boot so the first show is cheap (Keyboard).
    readonly property int warmupFrames: 2
    // Debounce before hiding, so focus moving between two fields keeps the keyboard up.
    readonly property int hideDebounce: 60
    // Trackpad: labels fade out / back in.
    readonly property var trackpad: Motion.snappy
    // Candidate crossfade.
    readonly property int candidateFade: Motion.fast
    // Emoji grid: category jump.
    readonly property var emojiScroll: Motion.standard
    // Language name shown on the space bar after switching.
    readonly property int languageLabel: 1500
}
