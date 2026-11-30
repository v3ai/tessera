// Glow — soft round light built from stacked translucent discs (no shader needed,
// so it looks the same on the software renderer). Original work.
import QtQuick

Item {
    id: root
    property color color: "white"
    property real peak: 0.5
    property int layers: 14

    Repeater {
        model: root.layers
        Rectangle {
            required property int index
            readonly property real t: (index + 1) / root.layers
            anchors.centerIn: parent
            width: root.width * (1 - t * 0.92)
            height: width
            radius: width / 2
            color: root.color
            opacity: root.peak / root.layers * 1.8
        }
    }
}
