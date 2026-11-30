// Motion — animation vocabulary. OWNED BY CORE.
//
// Springs are described by `response` (seconds; period of the undamped
// oscillation — smaller is faster) and `dampingFraction` (1 = no overshoot).
// Use them with:
//   * SpringValue { preset: Motion.snappy }          — gesture-driven, interruptible (C++)
//   * Behavior on x { SpringBehavior { preset: Motion.bouncy } }  — simple property springs
// Durations/easings are for things that are not physical (fades, cross-fades).
pragma Singleton
import QtQuick

QtObject {
    id: motion

    readonly property bool reduced: ShellState.reduceMotion
    // Multiply durations by this (tests may set ShellState.reduceMotion to make things instant-ish).
    readonly property real timeScale: reduced ? 0.01 : 1.0

    // ---------------------------------------------------------------- springs
    readonly property var smooth:  ({ response: 0.50, dampingFraction: 1.00 })  // no bounce: sheets, fades in space
    readonly property var standard: ({ response: 0.55, dampingFraction: 0.825 }) // the default spring
    readonly property var snappy:  ({ response: 0.35, dampingFraction: 0.90 })  // panels following a flick (CC, NC)
    readonly property var bouncy:  ({ response: 0.50, dampingFraction: 0.70 })  // icon launch/settle, jiggle drop
    readonly property var gentle:  ({ response: 0.80, dampingFraction: 1.00 })  // wallpaper zoom, lock fade
    readonly property var interactive: ({ response: 0.15, dampingFraction: 0.86 }) // rubber-banding behind a finger
    readonly property var appLaunch: ({ response: 0.42, dampingFraction: 0.88 })
    readonly property var appClose:  ({ response: 0.38, dampingFraction: 0.92 })

    // ---------------------------------------------------------------- durations (ms)
    readonly property int instant: Math.round(80 * timeScale)
    readonly property int fast: Math.round(150 * timeScale)
    readonly property int normal: Math.round(250 * timeScale)
    readonly property int slow: Math.round(350 * timeScale)
    readonly property int verySlow: Math.round(500 * timeScale)

    // ---------------------------------------------------------------- easing
    readonly property int easeOut: Easing.OutCubic
    readonly property int easeInOut: Easing.InOutCubic
    // Standard ease-in-out curve as a bezier (use with Easing.BezierSpline).
    readonly property var standardCurve: [0.25, 0.1, 0.25, 1.0, 1, 1]

    // ---------------------------------------------------------------- gesture helpers
    // Flick decision: project where a release at `velocity` (px/s) would come to rest.
    function project(position, velocity, deceleration) {
        var d = deceleration === undefined ? 0.998 : deceleration
        return position + (velocity / 1000.0) * d / (1 - d)
    }
    // Rubber-band an overscroll distance (diminishing returns past the limit).
    function rubberBand(offset, dimension, constant) {
        var c = constant === undefined ? 0.55 : constant
        var sign = offset < 0 ? -1 : 1
        var x = Math.abs(offset)
        return sign * (1.0 - (1.0 / ((x * c / dimension) + 1.0))) * dimension
    }
    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function mix(a, b, t) { return a + (b - a) * t }
    // Maps v from [inLo, inHi] to [outLo, outHi], clamped.
    function map(v, inLo, inHi, outLo, outHi) {
        var t = clamp((v - inLo) / (inHi - inLo), 0, 1)
        return outLo + (outHi - outLo) * t
    }

    // Qt SpringAnimation parameters equivalent to a {response, dampingFraction}
    // preset. SpringAnimation integrates in fixed 16 ms steps with
    // v += spring*dx - damping*v, so K = spring/0.016 and C = damping/0.016.
    function qtSpring(preset) {
        var omega = 2 * Math.PI / preset.response
        return { spring: omega * omega * 0.016, damping: 2 * preset.dampingFraction * omega * 0.016 }
    }
}
