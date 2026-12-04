// CalendarWidget — today's date and the next events.
// Events come from CalendarStore (mock events in TESSERA_MOCK, .ics files otherwise).
import QtQuick
import Tessera.Core

WidgetFrame {
    id: root
    size: "small"

    // Re-query once a minute and whenever the store changes.
    readonly property int minuteKey: Math.floor(Clock.now.getTime() / 60000)
    readonly property date dayStart: {
        minuteKey
        return new Date(Clock.now.getFullYear(), Clock.now.getMonth(), Clock.now.getDate())
    }
    readonly property var upcoming: {
        CalendarStore.revision
        var from = dayStart
        var to = new Date(from.getFullYear(), from.getMonth(), from.getDate() + 7)
        var now = Clock.now
        var all = CalendarStore.eventsBetween(from, to)
        var out = []
        for (var i = 0; i < all.length; ++i) {
            var e = all[i]
            // all-day events stay until their day is over; timed events until they end
            if (e.allDay ? e.end > now : (e.end > now || (e.end.getTime() === e.start.getTime() && e.start >= now)))
                out.push(e)
        }
        return out
    }
    readonly property var next: upcoming.length > 0 ? upcoming[0] : null
    readonly property int maxRows: isLarge ? 5 : 3

    function timeText(d: var): var { return Qt.formatTime(d, Clock.use24h ? "H:mm" : "h:mm ap") }
    function sameDay(a: var, b: var): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
    }
    function dayName(d: var): var {
        if (sameDay(d, Clock.now)) return qsTr("Today")
        var t = new Date(Clock.now.getFullYear(), Clock.now.getMonth(), Clock.now.getDate() + 1)
        if (sameDay(d, t)) return qsTr("Tomorrow")
        return Qt.formatDate(d, "dddd")
    }
    function subtitle(e: var, withDay: var): var {
        var s = e.allDay ? qsTr("All day") : timeText(e.start) + " – " + timeText(e.end)
        if (withDay && !sameDay(e.start, Clock.now)) s = dayName(e.start) + ", " + (e.allDay ? qsTr("all day") : timeText(e.start))
        return s
    }

    component EventRow: Item {
        id: row
        property var ev
        property bool compact: false
        property bool withDay: false
        height: compact ? 34 : 40
        width: parent ? parent.width : 100
        Rectangle {
            id: bar
            width: 3.5; radius: 1.75
            height: parent.height - 6
            anchors.verticalCenter: parent.verticalCenter
            color: WidgetStyle.named(row.ev.color)
        }
        Column {
            anchors.left: bar.right
            anchors.leftMargin: Theme.spacing.s
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            ShellText {
                width: parent.width
                text: row.ev.title
                font: WidgetStyle.font(15, Font.DemiBold, 0)
                color: Theme.label
            }
            ShellText {
                width: parent.width
                text: root.subtitle(row.ev, row.withDay)
                font: Theme.footnote
                color: Theme.secondaryLabel
            }
        }
    }

    // ------------------------------------------------------------------ date block
    Column {
        id: dateBlock
        objectName: "calendarDate"
        width: root.isMedium ? root.innerWidth * 0.3 : root.innerWidth
        visible: !root.isLarge
        spacing: -2
        ShellText {
            objectName: "calendarWeekday"
            text: Qt.formatDate(Clock.now, "dddd").toUpperCase()
            font: WidgetStyle.font(13, Font.Bold, 0.3)
            color: Theme.red
            width: parent.width
        }
        ShellText {
            objectName: "calendarDay"
            text: Clock.now.getDate()
            font: WidgetStyle.font(root.isSmall ? 40 : 52, Font.Light, -1)
            color: Theme.label
        }
    }

    // small: next event
    Column {
        visible: root.isSmall
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: 2
        Loader {
            active: root.next !== null
            width: parent.width
            sourceComponent: Component {
                EventRow { ev: root.next; compact: true; withDay: true; width: parent ? parent.width : 100 }
            }
        }
        ShellText {
            visible: root.next === null
            text: qsTr("No more events")
            font: Theme.footnote
            color: Theme.secondaryLabel
            width: parent.width
        }
    }

    // medium: list at the right
    Column {
        objectName: "calendarList"
        visible: root.isMedium
        x: root.innerWidth * 0.34
        width: root.innerWidth - x
        height: root.innerHeight
        spacing: 2
        Repeater {
            model: root.isMedium ? root.upcoming.slice(0, 3) : []
            EventRow {
                required property var modelData
                ev: modelData
                compact: true
                withDay: true
            }
        }
        ShellText {
            visible: root.upcoming.length === 0
            width: parent.width
            height: root.innerHeight
            verticalAlignment: Text.AlignVCenter
            text: qsTr("No upcoming events")
            font: Theme.subheadline
            color: Theme.secondaryLabel
        }
    }

    // large: header + grouped list
    Item {
        visible: root.isLarge
        anchors.fill: parent
        Row {
            id: largeHeader
            spacing: Theme.spacing.m
            ShellText {
                objectName: "calendarDayLarge"
                text: Clock.now.getDate()
                font: WidgetStyle.font(48, Font.Light, -1)
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                ShellText {
                    text: Qt.formatDate(Clock.now, "dddd").toUpperCase()
                    font: WidgetStyle.font(13, Font.Bold, 0.3)
                    color: Theme.red
                }
                ShellText {
                    text: Qt.formatDate(Clock.now, "MMMM yyyy")
                    font: Theme.subheadline
                    color: Theme.secondaryLabel
                }
            }
        }
        Column {
            objectName: "calendarListLarge"
            y: largeHeader.height + Theme.spacing.s
            width: parent.width
            spacing: 2
            Repeater {
                model: root.isLarge ? root.upcoming.slice(0, root.maxRows) : []
                Column {
                    required property var modelData
                    required property int index
                    width: parent.width
                    ShellText {
                        // day heading when the day changes
                        readonly property bool show: index === 0 || !root.sameDay(root.upcoming[index - 1].start, modelData.start)
                        visible: show
                        height: show ? 22 : 0
                        text: root.dayName(modelData.start)
                        font: WidgetStyle.font(12, Font.DemiBold, 0)
                        color: Theme.secondaryLabel
                        width: parent.width
                        verticalAlignment: Text.AlignBottom
                    }
                    EventRow { ev: modelData; compact: true; width: parent.width }
                }
            }
            ShellText {
                visible: root.upcoming.length === 0
                width: parent.width
                text: qsTr("No upcoming events")
                font: Theme.subheadline
                color: Theme.secondaryLabel
            }
        }
    }
}
