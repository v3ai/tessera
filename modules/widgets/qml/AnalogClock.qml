// AnalogClock — a round clock face drawn from primitives (original design).
// Hour/minute hands follow the wall clock; the seconds hand ticks on a spring.
import QtQuick
import Tessera.Core

Item {
    id: root
    property date time: Clock.now
    // Offset from UTC in minutes for a world clock; NaN = local time.
    property real utcOffsetMinutes: NaN
    property bool showSeconds: true
    property color handColor: Theme.label
    property color secondColor: Theme.orange

    readonly property date local: isNaN(utcOffsetMinutes)
        ? time : new Date(time.getTime() + (utcOffsetMinutes + time.getTimezoneOffset()) * 60000)
    readonly property real hourAngle: ((local.getHours() % 12) + local.getMinutes() / 60) * 30
    readonly property real minuteAngle: (local.getMinutes() + local.getSeconds() / 60) * 6
    // Monotonic, so the spring never swings back through the wrap at 59 -> 0.
    readonly property real secondTotal: Math.floor(time.getTime() / 1000) * 6
    property real secondAngle: secondTotal
    property bool _ready: false
    Behavior on secondAngle {
        enabled: root._ready
        SpringBehavior { preset: Motion.bouncy }
    }
    Component.onCompleted: _ready = true

    function _near(a: var, b: var, tol: var): bool {
        var d = Math.abs(((a - b) % 360 + 540) % 360 - 180)
        return d < tol
    }
    implicitWidth: 120
    implicitHeight: 120
    readonly property real d: Math.min(width, height)

    Rectangle {
        anchors.centerIn: parent
        width: root.d
        height: root.d
        radius: width / 2
        color: ShellState.darkMode ? Qt.rgba(0, 0, 0, 0.38) : Qt.rgba(1, 1, 1, 0.62)
        border.width: 0.5
        border.color: ShellState.darkMode ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.08)
    }

    // minute ticks (every 5th is longer; the quarter hours get numerals)
    Repeater {
        model: 12
        Item {
            required property int index
            anchors.centerIn: parent
            rotation: index * 30
            visible: index % 3 !== 0
            Rectangle {
                x: -width / 2
                y: -root.d / 2 + root.d * 0.065
                width: Math.max(1.5, root.d * 0.016)
                height: root.d * 0.055
                radius: width / 2
                color: Theme.secondaryLabel
            }
        }
    }
    Repeater {
        model: [{ n: "12", a: 0 }, { n: "3", a: 90 }, { n: "6", a: 180 }, { n: "9", a: 270 }]
        ShellText {
            required property var modelData
            readonly property real r: root.d / 2 - root.d * 0.16
            x: root.width / 2 + Math.sin(modelData.a * Math.PI / 180) * r - width / 2
            y: root.height / 2 - Math.cos(modelData.a * Math.PI / 180) * r - height / 2
            text: modelData.n
            // hide the numeral while a hand sweeps over it
            opacity: (root._near(root.minuteAngle, modelData.a, 16) || root._near(root.hourAngle, modelData.a, 12)) ? 0 : 1
            Behavior on opacity { SpringBehavior { preset: Motion.fade } }
            font: WidgetStyle.font(Math.round(root.d * 0.15), Font.DemiBold, 0)
            color: Theme.label
            horizontalAlignment: Text.AlignHCenter
        }
    }

    // hour hand
    Item {
        anchors.centerIn: parent
        rotation: root.hourAngle
        Rectangle {
            x: -width / 2; y: -root.d * 0.25
            width: Math.max(3, root.d * 0.045); height: root.d * 0.25 + width / 2
            radius: width / 2
            color: root.handColor
        }
    }
    // minute hand
    Item {
        anchors.centerIn: parent
        rotation: root.minuteAngle
        Rectangle {
            x: -width / 2; y: -root.d * 0.37
            width: Math.max(2.5, root.d * 0.034); height: root.d * 0.37 + width / 2
            radius: width / 2
            color: root.handColor
        }
    }
    // seconds hand + hub
    Item {
        anchors.centerIn: parent
        rotation: root.secondAngle
        visible: root.showSeconds
        Rectangle {
            x: -width / 2; y: -root.d * 0.40
            width: Math.max(1.5, root.d * 0.014); height: root.d * 0.40 + root.d * 0.05
            radius: width / 2
            color: root.secondColor
        }
    }
    Rectangle {
        anchors.centerIn: parent
        width: root.d * 0.07; height: width; radius: width / 2
        color: root.showSeconds ? root.secondColor : root.handColor
    }
    Rectangle {
        anchors.centerIn: parent
        width: root.d * 0.025; height: width; radius: width / 2
        color: ShellState.darkMode ? "#000000" : "#FFFFFF"
    }
}
