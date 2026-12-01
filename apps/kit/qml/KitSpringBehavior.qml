// KitSpringBehavior - a SpringAnimation configured from a KitMotion preset.
//   Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
import QtQuick

SpringAnimation {
    property var preset: KitMotion.standard
    // Reduce motion keeps the pace but removes the bounce (KitMotion.effective).
    readonly property var _p: KitMotion.qtSpring(KitMotion.effective(preset))
    // Tests (KitSettings.instantAnimations): a very stiff, critically damped spring settles in a few frames.
    spring: KitSettings.instantAnimations ? 2000 : _p.spring
    damping: KitSettings.instantAnimations ? 1.0 : _p.damping
    mass: 1.0
    epsilon: 0.05
}
