// DateTimeWheels - date (+ time) wheel picker for the event editor.
//   DateTimeWheels { value: someDate; allDay: false; onEdited: (d) => ... }
// `edited` fires live while a wheel turns. Setting `value` from outside repositions the wheels.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    property var value: new Date()
    property bool allDay: false
    property bool showDate: true            // false: hour and minute wheels only (time pill)
    signal edited(var date)

    implicitHeight: 180
    height: implicitHeight

    property var _anchor: H.startOfDay(value)
    property bool _selfEdit: false
    readonly property int _span: 3650

    function _compose(dayOff, hour, minute) {
        const a = root._anchor
        return new Date(a.getFullYear(), a.getMonth(), a.getDate() + dayOff, hour, minute)
    }
    function _emit() {
        const d = _compose(dateWheel.current - _span, hourWheel.current, minuteWheel.current * 5)
        root._selfEdit = true
        root.edited(d)
        root._selfEdit = false
    }
    onValueChanged: {
        if (_selfEdit)
            return
        // an outside change: re-centre the date wheel on the new day
        _anchor = H.startOfDay(value)
        dateWheel.value = _span
        hourWheel.value = value.getHours()
        minuteWheel.value = Math.round(value.getMinutes() / 5) % 12
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: KitTheme.spacing.s
        anchors.rightMargin: KitTheme.spacing.s
        WheelColumn {
            id: dateWheel
            objectName: "dateWheel"
            visible: root.showDate || root.allDay
            width: root.allDay ? parent.width : (root.showDate ? parent.width * 0.5 : 0)
            height: parent.height
            count: root._span * 2 + 1
            value: root._span
            alignment: Text.AlignHCenter
            labelAt: function (i) {
                const d = new Date(root._anchor.getFullYear(), root._anchor.getMonth(), root._anchor.getDate() + i - root._span)
                if (H.sameDay(d, CalendarStore.now))
                    return "Today"
                return H.shortDate(d)
            }
            onPicked: root._emit()
        }
        WheelColumn {
            id: hourWheel
            objectName: "hourWheel"
            visible: !root.allDay
            width: root.showDate ? parent.width * 0.25 : parent.width * 0.5
            height: parent.height
            count: 24
            modulo: 24
            value: root.value.getHours()
            alignment: Text.AlignRight
            labelAt: function (i) { return H.pad2(i) }
            onPicked: root._emit()
        }
        WheelColumn {
            id: minuteWheel
            objectName: "minuteWheel"
            visible: !root.allDay
            width: root.showDate ? parent.width * 0.25 : parent.width * 0.5
            height: parent.height
            count: 12
            modulo: 12
            value: Math.round(root.value.getMinutes() / 5) % 12
            alignment: Text.AlignLeft
            labelAt: function (i) { return H.pad2(i * 5) }
            onPicked: root._emit()
        }
    }
}
