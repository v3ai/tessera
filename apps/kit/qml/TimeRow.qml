// TimeRow - a form row with a title and a time pill; tapping the pill expands 216 pt of
// hour / minute wheels inside the row (the rows below move down, an enclosing list scrolls to
// keep the wheels visible); tapping it again collapses them.
//
//   InsetGroupedList { ... TimeRow { title: "Alarm"; date: model.at; onCommitted: (d) => model.at = d } }
//
// The pill is accent coloured while collapsed and label coloured while open. edited(date) fires
// live, committed(date) when the wheels settle.
import QtQuick

Item {
    id: root
    property string title: "Time"
    property var date: new Date()
    property int minuteInterval: 1
    property var locale: Qt.locale()
    property bool use24h: !/a/i.test(locale.timeFormat(Locale.ShortFormat))
    readonly property bool expanded: picker._timeExpanded
    signal edited(var date)
    signal committed(var date)

    width: parent ? parent.width : 360
    implicitHeight: KitTheme.rowHeight + picker.height - 34
    height: implicitHeight
    Accessible.role: Accessible.Grouping
    Accessible.name: title

    KitText {
        x: KitTheme.margin
        y: (KitTheme.rowHeight - height) / 2
        text: root.title
        font: KitTheme.body
        color: KitTheme.label
    }
    DatePicker {
        id: picker
        objectName: "timeRowPicker"
        x: 0
        y: 5
        width: parent.width - 16
        height: implicitHeight
        mode: "time"
        style: "inline"
        date: root.date
        minuteInterval: root.minuteInterval
        locale: root.locale
        use24h: root.use24h
        onEdited: (d) => root.edited(d)
        onCommitted: (d) => {
            root.date = d
            root.committed(d)
        }
    }
}
