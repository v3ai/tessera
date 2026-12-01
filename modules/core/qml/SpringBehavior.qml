// SpringBehavior — a Qt SpringAnimation configured from a Motion preset.
//   Behavior on y { SpringBehavior { preset: Motion.snappy } }
// Interruptible: retargeting mid-flight keeps the current velocity.
// For gesture hand-off with an explicit fling velocity use SpringValue instead.
// Reduce motion clamps the damping to >= 1 (no overshoot); Session.instantAnimations makes it jump
// to the target on its first tick.
import QtQuick

SpringAnimation {
    property var preset: Motion.standard
    readonly property var _p: Motion.qtSpring(Motion.effective(preset))
    spring: _p.spring
    damping: _p.damping
    mass: 1.0
    // SpringAnimation snaps to `to` once within epsilon: a huge epsilon finishes at once.
    epsilon: Motion.instantAnimations ? 1e9 : 0.05
}
