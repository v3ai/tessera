// SpringBehavior — a Qt SpringAnimation configured from a Motion preset.
//   Behavior on y { SpringBehavior { preset: Motion.snappy } }
// Interruptible: retargeting mid-flight keeps the current velocity.
// For gesture hand-off with an explicit fling velocity use SpringValue instead.
import QtQuick

SpringAnimation {
    property var preset: Motion.standard
    readonly property var _p: Motion.qtSpring(preset)
    spring: _p.spring
    damping: _p.damping
    mass: 1.0
    epsilon: 0.05
}
