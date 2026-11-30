// KitSpringBehavior - a SpringAnimation configured from a KitMotion preset.
//   Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
import QtQuick

SpringAnimation {
    property var preset: KitMotion.standard
    readonly property var _p: KitMotion.qtSpring(preset)
    // Reduce motion: a very stiff, critically damped spring settles in a few frames.
    spring: KitMotion.reduced ? 2000 : _p.spring
    damping: KitMotion.reduced ? 1.0 : _p.damping
    mass: 1.0
    epsilon: 0.05
}
