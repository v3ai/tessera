// Presence - wraps a bar item so that showing / hiding springs (scale + fade)
// and the surrounding Row reflows smoothly instead of popping.
//   Presence { shown: cond; IndicatorGlyph { ... } }
// `visible` is false once fully hidden, so the Row skips it (no stray spacing).
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool shown: true
    default property alias content: holder.data
    readonly property real presence: spring.value
    readonly property alias spring: spring

    readonly property bool active: spring.value > 0.001 || shown
    visible: active
    opacity: Motion.clamp(spring.value, 0, 1)
    width: holder.childrenRect.width * Math.max(0, spring.value)
    height: holder.childrenRect.height

    SpringValue { id: spring; preset: Motion.snappy; epsilon: 0.002 }
    onShownChanged: spring.animateTo(shown ? 1 : 0)
    Component.onCompleted: spring.snapTo(shown ? 1 : 0)

    Item {
        id: holder
        width: childrenRect.width
        height: childrenRect.height
        anchors.verticalCenter: parent.verticalCenter
        transformOrigin: Item.Left
        scale: Motion.mix(0.4, 1, Motion.clamp(spring.value, 0, 1))
    }
}
