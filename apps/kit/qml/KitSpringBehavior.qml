// KitSpringBehavior - a SpringAnimation configured from a KitMotion preset.
//   Behavior on y { KitSpringBehavior { preset: KitMotion.snappy } }
import QtQuick

SpringAnimation {
    property var preset: KitMotion.standard
    readonly property var _p: KitMotion.qtSpring(preset)
    spring: _p.spring
    damping: _p.damping
    mass: 1.0
    epsilon: 0.05
}
