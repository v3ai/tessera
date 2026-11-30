// SignalBars - four ascending cellular bars; `level` of them filled, the rest dimmed.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "signalBars"
    property int level: 4
    property color color: Theme.label
    readonly property real barWidth: 3
    readonly property real gap: 1.5
    implicitWidth: 4 * barWidth + 3 * gap
    implicitHeight: 12

    Repeater {
        model: 4
        Rectangle {
            required property int index
            width: root.barWidth
            height: 4 + index * 2.67
            x: index * (root.barWidth + root.gap)
            y: root.height - height
            radius: 1
            color: root.color
            opacity: index < root.level ? 1.0 : 0.32
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
    }
}
