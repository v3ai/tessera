// KitMotion - spring presets and gesture helpers for Tessera apps.
// Presets are {response, dampingFraction}; use them with KitSpring (gesture
// hand-off) or SpringBehavior-style animations (KitSpringBehavior).
// The block between the markers mirrors modules/core/qml/Motion.qml (ctest kit.token_sync).
pragma Singleton
import QtQuick

QtObject {
    id: motion

    readonly property bool reduced: KitSettings.reduceMotion
    readonly property real timeScale: reduced ? 0.01 : 1.0

    // @shared-tokens begin modules/core/qml/Motion.qml
    readonly property var smooth:  ({ response: 0.50, dampingFraction: 1.00 })  // no bounce: sheets, fades in space
    readonly property var standard: ({ response: 0.55, dampingFraction: 0.825 }) // the default spring
    readonly property var snappy:  ({ response: 0.35, dampingFraction: 0.90 })  // panels following a flick (CC, NC)
    readonly property var bouncy:  ({ response: 0.50, dampingFraction: 0.70 })  // icon launch/settle, jiggle drop
    readonly property var gentle:  ({ response: 0.80, dampingFraction: 1.00 })  // wallpaper zoom, lock fade
    readonly property var interactive: ({ response: 0.15, dampingFraction: 0.86 }) // rubber-banding behind a finger
    // @shared-tokens end

    // ---- Control presets (kit-controls spec, section 2.2). A motion started by a tap does not
    // bounce; a motion that continues a gesture with momentum may.
    readonly property var press: ({ response: 0.22, dampingFraction: 0.75 })        // press-in / out scale
    readonly property var thumb: ({ response: 0.35, dampingFraction: 0.72 })        // switch knob, thumb after a drag
    readonly property var lens: ({ response: 0.30, dampingFraction: 0.65 })         // knob swelling into the lens
    readonly property var segment: ({ response: 0.38, dampingFraction: 0.85 })      // segmented thumb after a tap
    readonly property var popIn: ({ response: 0.38, dampingFraction: 0.80 })        // menus / popovers growing out
    readonly property var popOut: ({ response: 0.28, dampingFraction: 1.00 })       // the same collapsing back
    readonly property var present: smooth                                           // sheets presented by a tap
    readonly property var sheetRelease: ({ response: 0.45, dampingFraction: 0.86 }) // sheet after a drag
    readonly property var alertIn: ({ response: 0.40, dampingFraction: 0.85 })      // alert card scale
    readonly property var wheelSnap: ({ response: 0.30, dampingFraction: 1.00 })    // wheel settling on a row
    readonly property var progress: ({ response: 0.40, dampingFraction: 1.00 })     // progress value changes
    // Deceleration rates for project(): normal scrolling and "fast" (detents, wheel rows).
    readonly property real decelerationNormal: 0.998
    readonly property real decelerationFast: 0.99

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
