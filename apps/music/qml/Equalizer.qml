import QtQuick
import Tessera.Kit

// Three bars that dance while `running` (the "this is playing" mark next to a row).
Item {
    id: root
    property bool running: false
    property color color: KitTheme.pink
    property real phase: 0
    implicitWidth: 16
    implicitHeight: 16

    NumberAnimation on phase {
        running: root.running && !KitSettings.reduceMotion
        from: 0
        to: Math.PI * 2
        duration: 1100
        loops: Animation.Infinite
    }

    Repeater {
        model: 3
        Rectangle {
            required property int index
            readonly property real level: root.running
                ? 0.35 + 0.65 * Math.abs(Math.sin(root.phase * (index === 1 ? 2 : 1) + index * 1.7))
                : 0.3
            x: index * 6
            width: 4
            height: root.height * level
            y: root.height - height
            radius: 1.5
            color: root.color
        }
    }
}
