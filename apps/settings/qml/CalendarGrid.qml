import QtQuick
import Tessera.Kit

// Month grid for the inline Date & Time picker: month title with previous/next buttons, weekday
// initials (week starts Monday), up to six weeks of day cells. The selected day is a filled accent
// circle; today (the system date) is drawn in accent.
//   CalendarGrid { year: 2026; month: 6; day: 1; onPicked: (y, m, d) => ... }
Item {
    id: grid
    property int year: 2026
    property int month: 1              // 1..12
    property int day: 1
    // The month on screen (may differ from the selected date while browsing).
    property int shownYear: year
    property int shownMonth: month
    signal picked(int year, int month, int day)

    readonly property real cell: Math.floor((width - 2 * KitTheme.margin) / 7)
    readonly property int firstWeekday: (new Date(shownYear, shownMonth - 1, 1).getDay() + 6) % 7   // 0 = Monday
    readonly property int daysInMonth: new Date(shownYear, shownMonth, 0).getDate()
    readonly property int weeks: Math.ceil((firstWeekday + daysInMonth) / 7)
    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July",
                                       "August", "September", "October", "November", "December"]

    function step(delta) {
        let m = shownMonth + delta, y = shownYear
        if (m < 1) { m = 12; --y }
        if (m > 12) { m = 1; ++y }
        shownMonth = m
        shownYear = y
        KitHaptics.selection()
    }

    implicitHeight: header.height + weekdays.height + weeks * cell + KitTheme.spacing.s
    width: parent ? parent.width : 361

    Item {
        id: header
        width: parent.width
        height: KitTheme.rowHeight
        KitText {
            objectName: "calendarMonth"
            x: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            text: grid.monthNames[grid.shownMonth - 1] + " " + grid.shownYear
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.headline.pixelSize
            font.weight: Font.DemiBold
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.spacing.s
            height: parent.height
            Repeater {
                model: [{ name: "prevMonth", icon: "chevron-left", delta: -1 }, { name: "nextMonth", icon: "chevron-right", delta: 1 }]
                delegate: Item {
                    required property var modelData
                    objectName: modelData.name
                    width: KitTheme.rowHeight
                    height: KitTheme.rowHeight
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.delta < 0 ? "Previous month" : "Next month"
                    KitIcon {
                        anchors.centerIn: parent
                        name: parent.modelData.icon
                        size: 20
                        strokeWidth: 2.4
                        color: KitTheme.accent
                    }
                    MouseArea { anchors.fill: parent; onClicked: grid.step(parent.modelData.delta) }
                }
            }
        }
    }

    Row {
        id: weekdays
        x: KitTheme.margin
        y: header.height
        height: 20
        Repeater {
            model: ["M", "T", "W", "T", "F", "S", "S"]
            KitText {
                required property string modelData
                width: grid.cell
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                font: KitTheme.caption1
                color: KitTheme.tertiaryLabel
            }
        }
    }

    Grid {
        x: KitTheme.margin
        y: weekdays.y + weekdays.height
        columns: 7
        Repeater {
            model: grid.weeks * 7
            delegate: Item {
                id: dayCell
                required property int index
                readonly property int dayNumber: index - grid.firstWeekday + 1
                readonly property bool real: dayNumber >= 1 && dayNumber <= grid.daysInMonth
                readonly property bool selected: real && grid.year === grid.shownYear && grid.month === grid.shownMonth && grid.day === dayNumber
                objectName: real ? "day-" + dayNumber : ""
                width: grid.cell
                height: grid.cell
                Accessible.role: Accessible.Button
                Accessible.name: real ? dayNumber + " " + grid.monthNames[grid.shownMonth - 1] : ""
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height) - 4
                    height: width
                    radius: width / 2
                    color: KitTheme.accent
                    visible: dayCell.selected
                }
                KitText {
                    anchors.centerIn: parent
                    visible: dayCell.real
                    text: dayCell.dayNumber
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: dayCell.selected ? Font.DemiBold : Font.Normal
                    color: dayCell.selected ? "#FFFFFF" : KitTheme.label
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: dayCell.real
                    onClicked: {
                        KitHaptics.selection()
                        grid.picked(grid.shownYear, grid.shownMonth, dayCell.dayNumber)
                    }
                }
            }
        }
    }
}
