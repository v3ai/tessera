// MiniMonth - one small month of the year overview. Today is a filled circle.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: mini
    readonly property color onAccent: Qt.rgba(1, 1, 1, 1) // no KitTheme token yet
    property int year: 2026
    property int month: 0
    readonly property bool isCurrentMonth: CalendarStore.now.getFullYear() === year && CalendarStore.now.getMonth() === month
    signal tapped()

    readonly property real cell: width / 7
    readonly property real titleHeight: 22
    readonly property real rowHeight: 15
    implicitHeight: titleHeight + 6 * rowHeight

    readonly property int lead: (new Date(year, month, 1).getDay() - H.firstDow() + 7) % 7
    readonly property int days: H.daysInMonth(year, month)

    KitText {
        objectName: "miniTitle"
        width: parent.width
        height: mini.titleHeight
        verticalAlignment: Text.AlignVCenter
        text: H.monthName(mini.month, false)
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.headline.pixelSize
        font.weight: Font.DemiBold
        color: mini.isCurrentMonth ? KitTheme.red : KitTheme.label
    }
    // Today's disc: one per mini month (under the day numbers), not one per day.
    readonly property int todaySlot: isCurrentMonth ? lead + CalendarStore.now.getDate() - 1 : -1
    Item {
        visible: mini.todaySlot >= 0
        x: (mini.todaySlot % 7) * mini.cell
        y: mini.titleHeight + Math.floor(mini.todaySlot / 7) * mini.rowHeight
        width: mini.cell
        height: mini.rowHeight
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) + 1
            height: width
            radius: width / 2
            color: KitTheme.red
        }
    }
    // One plain Text per day: a year of mini months is ~370 of them, and the overview builds a
    // whole year when it scrolls into view.
    Repeater {
        model: mini.days
        delegate: Text {
            required property int index
            readonly property int slot: mini.lead + index
            x: (slot % 7) * mini.cell
            y: mini.titleHeight + Math.floor(slot / 7) * mini.rowHeight
            width: mini.cell
            height: mini.rowHeight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: index + 1
            font: KitTheme.caption2
            color: slot === mini.todaySlot ? mini.onAccent : KitTheme.label
            textFormat: Text.PlainText
        }
    }
    MouseArea {
        objectName: "miniArea"
        anchors.fill: parent
        onClicked: mini.tapped()
        onDoubleClicked: mini.tapped()
    }
}
