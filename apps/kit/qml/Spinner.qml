// Spinner - activity indicator: 8 round-capped spokes whose bright head steps around discretely.
//   Spinner { running: model.loading }            // 20 pt (medium)
//   Spinner { size: 37 }                          // large
//
// One spoke per step, 8 steps per second (half speed under reduce motion); opacity falls from 1 at
// the head to 0.25 at the spoke behind it. With hidesWhenStopped (default) it fades out over
// 150 ms when stopped and back in when started. Spoke metrics scale with `size`.
import QtQuick

Item {
    id: root
    property bool running: true
    property real size: 20
    property color color: KitTheme.secondaryLabel
    property bool hidesWhenStopped: true
    readonly property int spokes: 8
    property int head: 0                         // index of the brightest spoke
    readonly property int stepInterval: KitMotion.reduced ? 250 : 125

    implicitWidth: size
    implicitHeight: size
    opacity: running || !hidesWhenStopped ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 150 } }

    Accessible.role: Accessible.Indicator
    Accessible.name: qsTr("In progress")

    Timer {
        interval: root.stepInterval
        repeat: true
        running: root.running && root.visible
        onTriggered: root.head = (root.head + 1) % root.spokes
    }

    readonly property real _len: size * 5.5 / 20
    readonly property real _w: size * 2.5 / 20
    readonly property real _inner: size * 4.5 / 20
    Repeater {
        model: root.spokes
        delegate: Rectangle {
            required property int index
            objectName: "spinnerSpoke" + index
            // steps behind the head: 0 = head, 7 = the spoke just ahead of it
            readonly property int behind: (root.head - index + root.spokes) % root.spokes
            width: root._w
            height: root._len
            radius: width / 2
            antialiasing: true
            color: root.color
            opacity: 1 - 0.75 * behind / (root.spokes - 1)
            x: root.width / 2 - width / 2
            y: root.height / 2 - root._inner - height
            transform: Rotation {
                origin.x: root._w / 2
                origin.y: root._inner + root._len
                angle: index * 360 / root.spokes
            }
        }
    }
}
