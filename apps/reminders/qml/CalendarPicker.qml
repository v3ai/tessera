import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// Month grid date picker (local until the Kit gains one, see docs/core-requests/kit-reminders.md).
Item {
    id: root
    property var selected: null          // JS Date or null
    property var today: new Date()
    property int viewYear: today.getFullYear()
    property int viewMonth: today.getMonth()
    readonly property int firstDow: Qt.locale().firstDayOfWeek
    signal picked(var day)

    implicitWidth: 340
    implicitHeight: 44 + 24 + 6 * 40 + 8

    function showMonthOf(d) {
        viewYear = d.getFullYear()
        viewMonth = d.getMonth()
    }
    function step(delta) {
        const d = new Date(viewYear, viewMonth + delta, 1)
        viewYear = d.getFullYear()
        viewMonth = d.getMonth()
        KitHaptics.selection()
    }

    Item {
        id: head
        width: parent.width
        height: 44
        KitText {
            objectName: "calendarTitle"
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.locale().monthName(root.viewMonth, Locale.LongFormat) + " " + root.viewYear
            font: KitTheme.headline
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            Item {
                objectName: "calendarPrev"
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Previous month")
                width: 44; height: 44
                KitIcon { anchors.centerIn: parent; name: "chevron-left"; size: 20; strokeWidth: 2.6; color: KitTheme.accent }
                MouseArea { anchors.fill: parent; onClicked: root.step(-1) }
            }
            Item {
                objectName: "calendarNext"
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Next month")
                width: 44; height: 44
                KitIcon { anchors.centerIn: parent; name: "chevron-right"; size: 20; strokeWidth: 2.6; color: KitTheme.accent }
                MouseArea { anchors.fill: parent; onClicked: root.step(1) }
            }
        }
    }
    Row {
        y: head.height
        width: parent.width
        Repeater {
            model: 7
            delegate: KitText {
                required property int index
                width: root.width / 7
                height: 24
                horizontalAlignment: Text.AlignHCenter
                text: Qt.locale().dayName((root.firstDow + index) % 7, Locale.NarrowFormat)
                font: KitTheme.caption1
                color: KitTheme.secondaryLabel
            }
        }
    }
    Repeater {
        model: Dates.monthGrid(root.viewYear, root.viewMonth, root.firstDow)
        delegate: Item {
            id: cell
            required property int index
            required property var modelData
            readonly property bool inMonth: modelData.getMonth() === root.viewMonth
            readonly property bool isSelected: root.selected !== null && Dates.sameDay(modelData, root.selected)
            readonly property bool isToday: Dates.sameDay(modelData, root.today)
            objectName: inMonth ? "day" + modelData.getDate() : ""
            x: (index % 7) * (root.width / 7)
            y: head.height + 24 + Math.floor(index / 7) * 40
            width: root.width / 7
            height: 40
            Rectangle {
                anchors.centerIn: parent
                width: 36
                height: 36
                radius: 18
                color: cell.isSelected ? KitTheme.accent : "transparent"
                border.width: cell.isToday && !cell.isSelected ? 1.5 : 0
                border.color: KitTheme.accent
                scale: cell.isSelected ? 1 : 0.92
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
                KitText {
                    anchors.centerIn: parent
                    text: cell.modelData.getDate()
                    elide: Text.ElideNone
                    font: cell.isSelected || cell.isToday ? KitTheme.headline : KitTheme.body
                    color: cell.isSelected ? Qt.color("white") : (cell.isToday ? KitTheme.accent
                           : (cell.inMonth ? KitTheme.label : KitTheme.tertiaryLabel))
                }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    KitHaptics.selection()
                    root.selected = cell.modelData
                    if (!cell.inMonth)
                        root.showMonthOf(cell.modelData)
                    root.picked(cell.modelData)
                }
            }
        }
    }
}
