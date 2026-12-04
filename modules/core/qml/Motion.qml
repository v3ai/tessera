// Motion — animation vocabulary. OWNED BY CORE.
//
// Springs are described by `response` (seconds; period of the undamped
// oscillation — smaller is faster) and `dampingFraction` (1 = no overshoot).
// Use them with:
//   * SpringValue { preset: Motion.snappy }          — gesture-driven, interruptible (C++)
//   * Behavior on x { SpringBehavior { preset: Motion.bouncy } }  — simple property springs
// Durations/easings are for things that are not physical (fades, cross-fades).
//
// Reduce Motion (ShellState.reduceMotion, `reduced`) keeps finger tracking 1:1, clamps every spring
// to dampingFraction >= 1 (SpringValue and SpringBehavior do it themselves; use reducedPreset() for
// your own) and replaces slides/zooms with fades (`fade`). Durations are NOT shortened by it.
// Tests that want animations to finish at once set Session.instantAnimations (or
// TESSERA_INSTANT_ANIMATIONS=1): springs jump to their target and durations become 0.
pragma Singleton
import QtQuick

QtObject {
    id: motion

    readonly property bool reduced: ShellState.reduceMotion
    // Test speed-up (Session.instantAnimations): springs snap, durations are 0.
    readonly property bool instantAnimations: Session.instantAnimations
    // Multiply durations by this: 0 under Session.instantAnimations, else 1 (reduce motion keeps fades).
    readonly property real timeScale: instantAnimations ? 0 : 1.0

    // ---------------------------------------------------------------- springs
    readonly property var smooth:  ({ response: 0.50, dampingFraction: 1.00 })  // no bounce: sheets, fades in space
    readonly property var standard: ({ response: 0.55, dampingFraction: 0.825 }) // the default spring
    readonly property var snappy:  ({ response: 0.35, dampingFraction: 0.90 })  // panels following a flick (CC, NC)
    readonly property var bouncy:  ({ response: 0.50, dampingFraction: 0.70 })  // icon launch/settle, jiggle drop
    readonly property var gentle:  ({ response: 0.80, dampingFraction: 1.00 })  // wallpaper zoom, lock fade
    readonly property var interactive: ({ response: 0.15, dampingFraction: 0.86 }) // rubber-banding behind a finger
    readonly property var appLaunch: ({ response: 0.42, dampingFraction: 0.88 })
    readonly property var appClose:  ({ response: 0.38, dampingFraction: 0.92 })
    readonly property var push:      ({ response: 0.42, dampingFraction: 1.00 })  // navigation push/pop by tap, back-swipe completion
    readonly property var page:      ({ response: 0.35, dampingFraction: 1.00 })  // pagers (home pages, photo viewer)
    readonly property var bounceBack: ({ response: 0.50, dampingFraction: 1.00 }) // scroll content back inside its bounds
    readonly property var momentum:  ({ response: 0.45, dampingFraction: 0.80 })  // dismissals/snaps after a fling in its direction
    readonly property var fade:      ({ response: 0.30, dampingFraction: 1.00 })  // opacity-only; every reduce-motion replacement
    readonly property var keyboard:  ({ response: 0.38, dampingFraction: 1.00 })  // on-screen keyboard slide in/out
    // Control Center (overlays spec 2.1)
    readonly property var ccExpand:  ({ response: 0.40, dampingFraction: 0.86 })  // module expand / collapse
    readonly property var ccPress:   ({ response: 0.25, dampingFraction: 0.75 })  // press-hint growth of tiles
    readonly property var sliderRelease: ({ response: 0.30, dampingFraction: 0.60 }) // slider overdrag springing back
    // Controls shared with the Kit (kit-controls spec 2.2)
    readonly property var press:     ({ response: 0.22, dampingFraction: 0.75 })  // press-in/out scale of buttons, rows
    readonly property var thumb:     ({ response: 0.35, dampingFraction: 0.72 })  // switch knob travel, segmented thumb after a drag
    readonly property var lens:      ({ response: 0.30, dampingFraction: 0.65 })  // knob swelling into the lens on press
    readonly property var popIn:     ({ response: 0.38, dampingFraction: 0.80 })  // menus, popovers growing from their anchor
    readonly property var popOut:    ({ response: 0.28, dampingFraction: 1.00 })  // the same collapsing back

    // The preset as used under reduce motion: same response, no overshoot (zeta >= 1).
    function reducedPreset(p: var): var {
        return { response: p.response, dampingFraction: Math.max(1.0, p.dampingFraction) }
    }
    // `p` now: reducedPreset(p) while reduce motion is on, else p.
    function effective(p: var): var { return reduced ? reducedPreset(p) : p }
    // Deceleration rates per ms (motion spec 2.5): normal scrolling, fast (pagers, pickers).
    readonly property real decelerationNormal: 0.998
    readonly property real decelerationFast: 0.99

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
    function project(position: real, velocity: real, deceleration: real): real {
        var d = isNaN(deceleration) ? 0.998 : deceleration
        return position + (velocity / 1000.0) * d / (1 - d)
    }
    // Rubber-band an overscroll distance (diminishing returns past the limit).
    function rubberBand(offset: real, dimension: real, constant: real): real {
        var c = isNaN(constant) ? 0.55 : constant
        var sign = offset < 0 ? -1 : 1
        var x = Math.abs(offset)
        return sign * (1.0 - (1.0 / ((x * c / dimension) + 1.0))) * dimension
    }
    function clamp(v: real, lo: real, hi: real): real { return Math.max(lo, Math.min(hi, v)) }
    function mix(a: real, b: real, t: real): real { return a + (b - a) * t }
    // Maps v from [inLo, inHi] to [outLo, outHi], clamped.
    function map(v: real, inLo: real, inHi: real, outLo: real, outHi: real): real {
        var t = clamp((v - inLo) / (inHi - inLo), 0, 1)
        return outLo + (outHi - outLo) * t
    }

    // Qt SpringAnimation parameters equivalent to a {response, dampingFraction}
    // preset. SpringAnimation integrates in fixed 16 ms steps with
    // v += spring*dx - damping*v, so K = spring/0.016 and C = damping/0.016.
    function qtSpring(preset: var): var {
        var omega = 2 * Math.PI / preset.response
        return { spring: omega * omega * 0.016, damping: 2 * preset.dampingFraction * omega * 0.016 }
    }
}
