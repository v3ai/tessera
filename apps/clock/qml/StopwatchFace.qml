// StopwatchFace - analog stopwatch: seconds hand around the rim and a small 30-minute dial.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property real size: 280
    property real elapsedMs: 0
    readonly property real _sec: (elapsedMs / 1000) % 60
    readonly property real _min: (elapsedMs / 60000) % 30

    width: size
    height: size

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: KitTheme.tertiaryBackground
        border.width: 1
        border.color: KitTheme.separator
    }

    Repeater {
        model: 120
        delegate: Item {
            required property int index
            readonly property bool major: index % 10 === 0
            readonly property bool mid: index % 2 === 0
            anchors.centerIn: parent
            width: 0
            height: 0
            rotation: index * 3
            Rectangle {
                x: -width / 2
                y: -root.size / 2 + root.size * 0.03
                width: major ? 2 : 1
                height: major ? root.size * 0.05 : (mid ? root.size * 0.03 : root.size * 0.018)
                color: major ? KitTheme.label : KitTheme.tertiaryLabel
            }
        }
    }
    Repeater {
        model: 12
        delegate: KitText {
            required property int index
            readonly property real ang: (index + 1) * 30 * Math.PI / 180
            x: root.size / 2 + Math.sin(ang) * root.size * 0.375 - width / 2
            y: root.size / 2 - Math.cos(ang) * root.size * 0.375 - height / 2
            text: String((index + 1) * 5)
            font.family: KitTheme.displayFontFamily
            font.pixelSize: root.size * 0.065
            font.weight: Font.Medium
            width: implicitWidth
        }
    }

    // Minutes sub-dial in the upper half.
    Item {
        id: sub
        x: root.size / 2 - width / 2
        y: root.size * 0.25 - height / 2
        width: root.size * 0.28
        height: width
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: KitTheme.quaternaryLabel
        }
        Repeater {
            model: 6
            delegate: Item {
                required property int index
                anchors.centerIn: parent
                width: 0
                height: 0
                rotation: index * 60
                Rectangle {
                    x: -0.5
                    y: -sub.width / 2 + 2
                    width: 1
                    height: 5
                    color: KitTheme.tertiaryLabel
                }
            }
        }
        Item {
            anchors.centerIn: parent
            width: 0
            height: 0
            rotation: root._min * 12
            Rectangle {
                x: -1
                y: -sub.width * 0.42
                width: 2
                height: sub.width * 0.42 + 4
                radius: 1
                color: KitTheme.blue
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 6
            height: 6
            radius: 3
            color: KitTheme.blue
        }
    }

    Item {
        anchors.centerIn: parent
        width: 0
        height: 0
        rotation: root._sec * 6
        Rectangle {
            x: -1
            y: -root.size * 0.45
            width: 2
            height: root.size * 0.45 + root.size * 0.10
            radius: 1
            color: KitTheme.orange
        }
    }
    Rectangle {
        anchors.centerIn: parent
        width: 12
        height: 12
        radius: 6
        color: KitTheme.orange
        Rectangle {
            anchors.centerIn: parent
            width: 4
            height: 4
            radius: 2
            color: KitTheme.tertiaryBackground
        }
    }
}
