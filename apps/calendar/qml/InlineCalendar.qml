// InlineCalendar - a month grid that expands under a date pill in the event editor.
//   InlineCalendar { value: someDate; onPicked: (d) => ... }
// Month header with previous / next chevrons, weekday letters, one 40 pt row per week. The
// selected day is a filled circle in `tint`, today's number is in `tint`. Days are "calDay_<d>".
// Local until the Kit has an inline calendar (docs/core-requests/kit-calendar.md).
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: root
    objectName: "inlineCalendar"
    property var value: new Date()
    property color tint: KitTheme.red
    readonly property color selectedText: Qt.rgba(1, 1, 1, 1)   // no on-accent token yet
    property int year: value.getFullYear()
    property int month: value.getMonth()
    signal picked(var date)

    readonly property real headerH: 44
    readonly property real lettersH: 20
    readonly property real rowH: 40
    readonly property int lead: (new Date(year, month, 1).getDay() - H.firstDow() + 7) % 7
    readonly property int days: H.daysInMonth(year, month)
    readonly property int rows: Math.ceil((lead + days) / 7)
    implicitHeight: headerH + lettersH + rows * rowH + KitTheme.spacing.s
    height: implicitHeight

    // follow outside changes of the value (the shown month jumps to it)
    onValueChanged: { year = value.getFullYear(); month = value.getMonth() }

    function shift(n) {
        KitHaptics.selection()
        const d = new Date(year, month + n, 1)
        year = d.getFullYear()
        month = d.getMonth()
    }

    KitText {
        objectName: "calMonthTitle"
        x: KitTheme.margin
        height: root.headerH
        verticalAlignment: Text.AlignVCenter
        text: H.monthName(root.month, false) + " " + root.year
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.headline.pixelSize
        font.weight: Font.DemiBold
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: KitTheme.spacing.s
        height: root.headerH
        Repeater {
            model: [{ name: "calPrev", icon: "chevron-left", step: -1 }, { name: "calNext", icon: "chevron-right", step: 1 }]
            delegate: Item {
                required property var modelData
                objectName: modelData.name
                width: 44
                height: 44
                Accessible.role: Accessible.Button
                Accessible.name: modelData.step < 0 ? qsTr("Previous month") : qsTr("Next month")
                KitIcon {
                    anchors.centerIn: parent
                    name: parent.modelData.icon
                    size: 20
                    color: root.tint
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.shift(parent.modelData.step)
                }
            }
        }
    }
    Row {
        id: letters
        y: root.headerH
        x: KitTheme.spacing.s
        width: parent.width - 2 * KitTheme.spacing.s
        Repeater {
            model: 7
            delegate: KitText {
                required property int index
                width: letters.width / 7
                height: root.lettersH
                horizontalAlignment: Text.AlignHCenter
                text: Qt.locale().dayName((H.firstDow() + index) % 7, Locale.ShortFormat).toUpperCase()
                font: KitTheme.caption2
                color: KitTheme.secondaryLabel
            }
        }
    }
    Item {
        id: grid
        x: letters.x
        y: root.headerH + root.lettersH
        width: letters.width
        height: root.rows * root.rowH
        readonly property real cellW: width / 7
        Repeater {
            model: root.days
            delegate: Item {
                id: cell
                required property int index
                readonly property int slot: root.lead + index
                readonly property var date: new Date(root.year, root.month, index + 1)
                readonly property bool selected: H.sameDay(date, root.value)
                readonly property bool today: H.sameDay(date, CalendarStore.now)
                objectName: "calDay_" + (index + 1)
                x: (slot % 7) * grid.cellW
                y: Math.floor(slot / 7) * root.rowH
                width: grid.cellW
                height: root.rowH
                Accessible.role: Accessible.Button
                Accessible.name: H.fullDate(date)
                Accessible.selected: selected
                Rectangle {
                    anchors.centerIn: parent
                    width: 36
                    height: 36
                    radius: 18
                    color: root.tint
                    opacity: cell.selected ? 1 : 0
                    scale: cell.selected ? 1 : 0.6
                    Behavior on scale { KitSpringBehavior { preset: KitMotion.bouncy } }
                    Behavior on opacity { KitSpringBehavior { preset: KitMotion.snappy } }
                }
                KitText {
                    anchors.centerIn: parent
                    text: String(cell.index + 1)
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.title3.pixelSize
                    font.weight: cell.selected || cell.today ? Font.DemiBold : Font.Normal
                    color: cell.selected ? root.selectedText : (cell.today ? root.tint : KitTheme.label)
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        KitHaptics.selection()
                        root.picked(cell.date)
                    }
                }
            }
        }
    }
}
