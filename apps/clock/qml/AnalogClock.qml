// AnalogClock - round clock face with hour, minute and (optional) second hand.
//   AnalogClock { size: 200; hours: 10; minutes: 9; seconds: 30 }
// Fractions carry through: minutes 9.5 puts the minute hand between marks.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property real size: 160
    property real hours: 10
    property real minutes: 10
    property real seconds: 0
    property bool showSeconds: true
    property bool showNumerals: size >= 150
    property color faceColor: KitTheme.tertiaryBackground
    property color accent: KitTheme.orange

    readonly property real _hourAngle: ((hours % 12) + minutes / 60) * 30
    readonly property real _minuteAngle: (minutes + seconds / 60) * 6

    width: size
    height: size

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.faceColor
        border.width: 1
        border.color: KitTheme.separator
    }

    Repeater {
        model: 60
        delegate: Item {
            required property int index
            readonly property bool major: index % 5 === 0
            visible: major || root.size >= 110
            anchors.centerIn: parent
            width: 0
            height: 0
            rotation: index * 6
            Rectangle {
                x: -width / 2
                y: -root.size / 2 + root.size * 0.045
                width: major ? Math.max(1.5, root.size * 0.014) : Math.max(0.8, root.size * 0.006)
                height: major ? root.size * 0.05 : root.size * 0.025
                radius: width / 2
                color: major ? KitTheme.label : KitTheme.tertiaryLabel
            }
        }
    }

    Repeater {
        model: root.showNumerals ? 12 : 0
        delegate: KitText {
            required property int index
            readonly property real ang: (index + 1) * 30 * Math.PI / 180
            readonly property real rad: root.size * 0.33
            x: root.size / 2 + Math.sin(ang) * rad - width / 2
            y: root.size / 2 - Math.cos(ang) * rad - height / 2
            text: String(index + 1)
            font.family: KitTheme.displayFontFamily
            font.pixelSize: root.size * 0.115
            font.weight: Font.Medium
            color: KitTheme.label
            width: implicitWidth
        }
    }

    // Hands: zero-size items at the centre, rotated about it.
    Item {
        anchors.centerIn: parent
        width: 0
        height: 0
        rotation: root._hourAngle
        Rectangle {
            x: -width / 2
            y: -root.size * 0.25
            width: Math.max(2.5, root.size * 0.034)
            height: root.size * 0.25 + root.size * 0.03
            radius: width / 2
            color: KitTheme.label
        }
    }
    Item {
        anchors.centerIn: parent
        width: 0
        height: 0
        rotation: root._minuteAngle
        Rectangle {
            x: -width / 2
            y: -root.size * 0.38
            width: Math.max(2, root.size * 0.024)
            height: root.size * 0.38 + root.size * 0.03
            radius: width / 2
            color: KitTheme.label
        }
    }
    Item {
        visible: root.showSeconds
        anchors.centerIn: parent
        width: 0
        height: 0
        rotation: root.seconds * 6
        Rectangle {
            x: -width / 2
            y: -root.size * 0.40
            width: Math.max(1, root.size * 0.01)
            height: root.size * 0.40 + root.size * 0.09
            radius: width / 2
            color: root.accent
        }
    }
    Rectangle {
        anchors.centerIn: parent
        width: Math.max(6, root.size * 0.05)
        height: width
        radius: width / 2
        color: root.showSeconds ? root.accent : KitTheme.label
    }
}
