// KitMotion - spring presets and gesture helpers for Tessera apps.
// Presets are {response, dampingFraction}; use them with KitSpring (gesture
// hand-off) or SpringBehavior-style animations (KitSpringBehavior).
// The block between the markers mirrors modules/core/qml/Motion.qml (ctest kit.token_sync).
pragma Singleton
import QtQuick

QtObject {
    id: motion

    // Reduce motion (accessibility): springs lose their bounce, spatial transitions become
    // cross-fades (components check `reduced`); finger tracking and durations are unchanged.
    readonly property bool reduced: KitSettings.reduceMotion
    // Tests only (KitSettings.instantAnimations / TESSERA_INSTANT_ANIMATIONS=1): durations are 0.
    readonly property real timeScale: KitSettings.instantAnimations ? 0 : 1.0

    // @shared-tokens begin modules/core/qml/Motion.qml
    readonly property var smooth:  ({ response: 0.50, dampingFraction: 1.00 })  // no bounce: sheets, fades in space
    readonly property var standard: ({ response: 0.55, dampingFraction: 0.825 }) // the default spring
    readonly property var snappy:  ({ response: 0.35, dampingFraction: 0.90 })  // panels following a flick (CC, NC)
    readonly property var bouncy:  ({ response: 0.50, dampingFraction: 0.70 })  // icon launch/settle, jiggle drop
    readonly property var gentle:  ({ response: 0.80, dampingFraction: 1.00 })  // wallpaper zoom, lock fade
    readonly property var interactive: ({ response: 0.15, dampingFraction: 0.86 }) // rubber-banding behind a finger
    readonly property var push:      ({ response: 0.42, dampingFraction: 1.00 })  // navigation push/pop by tap, back-swipe completion
    readonly property var page:      ({ response: 0.35, dampingFraction: 1.00 })  // pagers (home pages, photo viewer)
    readonly property var bounceBack: ({ response: 0.50, dampingFraction: 1.00 }) // scroll content back inside its bounds
    readonly property var momentum:  ({ response: 0.45, dampingFraction: 0.80 })  // dismissals/snaps after a fling in its direction
    readonly property var fade:      ({ response: 0.30, dampingFraction: 1.00 })  // opacity-only; every reduce-motion replacement
    // Controls shared with core (kit-controls spec 2.2): a motion started by a tap does not bounce;
    // one that continues a gesture with momentum may.
    readonly property var press:     ({ response: 0.22, dampingFraction: 0.75 })  // press-in/out scale of buttons, rows
    readonly property var thumb:     ({ response: 0.35, dampingFraction: 0.72 })  // switch knob travel, segmented thumb after a drag
    readonly property var lens:      ({ response: 0.30, dampingFraction: 0.65 })  // knob swelling into the lens on press
    readonly property var popIn:     ({ response: 0.38, dampingFraction: 0.80 })  // menus, popovers growing from their anchor
    readonly property var popOut:    ({ response: 0.28, dampingFraction: 1.00 })  // the same collapsing back
    // Scroll deceleration: velocity retained per millisecond (3.2).
    readonly property real decelerationNormal: 0.998
    readonly property real decelerationFast: 0.99
    // @shared-tokens end

    // The preset as it should run now: with reduce motion the damping is clamped to >= 1.
    function effective(preset) {
        if (!reduced || preset.dampingFraction >= 1)
            return preset
        return { response: preset.response, dampingFraction: 1.0 }
    }

    // ---- Kit-only control presets (kit-controls spec, section 2.2); press / thumb / lens / popIn /
    // popOut are in the shared block.
    readonly property var segment: ({ response: 0.38, dampingFraction: 0.85 })      // segmented thumb after a tap
    readonly property var present: smooth                                           // sheets presented by a tap
    readonly property var sheetRelease: ({ response: 0.45, dampingFraction: 0.86 }) // sheet after a drag
    readonly property var alertIn: ({ response: 0.40, dampingFraction: 0.85 })      // alert card scale
    readonly property var wheelSnap: ({ response: 0.30, dampingFraction: 1.00 })    // wheel settling on a row
    readonly property var progress: ({ response: 0.40, dampingFraction: 1.00 })     // progress value changes
    // project() takes decelerationNormal (scrolling) or decelerationFast (detents, wheel rows).

    // Reduce motion replaces scale/zoom effects by this opacity cross-fade (not time-scaled).
    readonly property int crossFade: 150

    readonly property int fast: Math.round(150 * timeScale)
    readonly property int normal: Math.round(250 * timeScale)
    readonly property int slow: Math.round(350 * timeScale)

    // Where would a release at `velocity` (units/s) come to rest?
    function project(position, velocity, deceleration) {
        var d = deceleration === undefined ? 0.998 : deceleration
        return position + (velocity / 1000.0) * d / (1 - d)
    }
    function rubberBand(offset, dimension, constant) {
        var c = constant === undefined ? 0.55 : constant
        var sign = offset < 0 ? -1 : 1
        var x = Math.abs(offset)
        return sign * (1.0 - (1.0 / ((x * c / dimension) + 1.0))) * dimension
    }
    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function mix(a, b, t) { return a + (b - a) * t }
    function map(v, inLo, inHi, outLo, outHi) {
        var t = clamp((v - inLo) / (inHi - inLo), 0, 1)
        return outLo + (outHi - outLo) * t
    }
    // Qt SpringAnimation parameters equivalent to a preset (16 ms integration step).
    function qtSpring(preset) {
        var omega = 2 * Math.PI / preset.response
        return { spring: omega * omega * 0.016, damping: 2 * preset.dampingFraction * omega * 0.016 }
    }
}
