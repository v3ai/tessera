// TimePicker - wheels for a time of day (24 h, or 12 h with an AM / PM wheel).
//   TimePicker { hour: 7; minute: 30; use24h: false; onEdited: ... }
// `hour` is always 0..23, whichever display style is on.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property int hour: 7
    property int minute: 0
    property bool use24h: true
    signal edited()

    implicitHeight: 200
    implicitWidth: 320

    readonly property var _hours24: { const a = []; for (let i = 0; i < 24; ++i) a.push(i < 10 ? "0" + i : String(i)); return a }
    readonly property var _hours12: { const a = []; for (let i = 1; i <= 12; ++i) a.push(String(i)); return a }
    readonly property var _minutes: { const a = []; for (let i = 0; i < 60; ++i) a.push(i < 10 ? "0" + i : String(i)); return a }

    Rectangle {
        // selection band
        x: KitTheme.spacing.l
        width: parent.width - 2 * KitTheme.spacing.l
        height: hours.itemHeight
        y: hours.centerOffset
        radius: KitTheme.radius.small + 2
        color: KitTheme.tertiaryFill
    }

    // Equal columns across the picker; the AM / PM column sits at the right like on the hardware dials.
    readonly property real _colW: (width - 2 * KitTheme.spacing.l) / (use24h ? 2 : 3)

    Row {
        x: KitTheme.spacing.l
        height: parent.height
        WheelPicker {
            id: hours
            objectName: "hourWheel"
            width: root._colW
            height: parent.height
            fontSize: 26
            alignment: Text.AlignHCenter
            model: root.use24h ? root._hours24 : root._hours12
            wrap: true
            Binding { target: hours; property: "value"; value: root.use24h ? root.hour : (root.hour + 11) % 12 }
            onMoved: (i) => {
                if (root.use24h)
                    root.hour = i
                else
                    root.hour = (i + 1) % 12 + (root.hour >= 12 ? 12 : 0)
                root.edited()
            }
        }
        WheelPicker {
            id: minutes
            objectName: "minuteWheel"
            width: root._colW
            height: parent.height
            fontSize: 26
            alignment: Text.AlignHCenter
            model: root._minutes
            wrap: true
            Binding { target: minutes; property: "value"; value: root.minute }
            onMoved: (i) => { root.minute = i; root.edited() }
        }
        WheelPicker {
            id: ampm
            objectName: "ampmWheel"
            visible: !root.use24h
            width: visible ? root._colW : 0
            height: parent.height
            fontSize: 22
            wrap: false
            model: ["AM", "PM"]
            Binding { target: ampm; property: "value"; value: root.hour >= 12 ? 1 : 0 }
            onMoved: (i) => {
                root.hour = (root.hour % 12) + (i === 1 ? 12 : 0)
                root.edited()
            }
        }
    }
}
