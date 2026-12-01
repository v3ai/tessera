// CalendarsSheet - show or hide each calendar.
import QtQuick
import Tessera.Kit

Sheet {
    id: sheet
    objectName: "calendarsSheet"
    detents: ["medium", "large"]
    title: "Calendars"

    trailing: NavButton {
        objectName: "calendarsDone"
        tint: KitTheme.red
        text: "Done"
        bold: true
        onClicked: sheet.dismiss()
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.xs
        ListSection {
            Repeater {
                model: CalendarStore.calendars
                delegate: ListRow {
                    required property var modelData
                    objectName: "calRow_" + modelData.id
                    title: modelData.name
                    checkmark: modelData.visible
                    onClicked: {
                        KitHaptics.selection()
                        CalendarStore.setCalendarVisible(modelData.id, !modelData.visible)
                    }
                    Rectangle {
                        width: 14
                        height: 14
                        radius: 7
                        color: modelData.color
                        opacity: modelData.visible ? 1 : 0.35
                    }
                }
            }
        }
    }
}
