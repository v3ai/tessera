// EventRow - one occurrence in a day's agenda: time column, calendar colour bar, title and place.
// Lives in a ListSection / SwipeActions like a ListRow (isFirst / isLast / cornerRadius are set by them).
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Item {
    id: row
    property var occ: ({})
    property var day: new Date()
    property bool isLast: false
    property bool isFirst: false
    property real cornerRadius: 0
    property bool showSeparator: !isLast
    readonly property bool pressed: area.pressed
    signal clicked()
    signal longPressed(real x, real y)

    readonly property bool _past: !occ.allDay && occ.end !== undefined && occ.end.getTime() < CalendarStore.now.getTime()
    readonly property real timeWidth: 84

    implicitWidth: parent ? parent.width : 320
    width: implicitWidth
    implicitHeight: Math.max(60, textCol.implicitHeight + 24)
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: row.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: row.pressed ? 0 : KitMotion.normal } }
    }

    // time column
    Column {
        x: KitTheme.margin
        width: row.timeWidth - KitTheme.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        KitText {
            width: parent.width
            text: row.occ.allDay ? "all-day" : H.timeText(row.occ.start)
            font: row.occ.allDay ? KitTheme.footnote : KitTheme.subheadline
            color: row.occ.allDay ? KitTheme.secondaryLabel : KitTheme.label
            opacity: row._past ? 0.55 : 1
        }
        KitText {
            width: parent.width
            visible: !row.occ.allDay && row.occ.end !== undefined && row.occ.end.getTime() > row.occ.start.getTime()
            text: row.occ.allDay || row.occ.end === undefined ? "" : H.timeText(row.occ.end)
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }
    Rectangle {
        id: bar
        objectName: "eventBar"
        x: KitTheme.margin + row.timeWidth
        anchors.verticalCenter: parent.verticalCenter
        width: 4
        height: parent.height - 20
        radius: 2
        color: row.occ.color !== undefined ? row.occ.color : KitTheme.accent
        opacity: row._past ? 0.45 : 1
    }
    Column {
        id: textCol
        x: bar.x + bar.width + KitTheme.spacing.m
        width: parent.width - x - KitTheme.margin - (rep.visible ? 24 : 0)
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        KitText {
            objectName: "eventTitle"
            width: parent.width
            text: row.occ.title !== undefined && row.occ.title !== "" ? row.occ.title : "New Event"
            font: KitTheme.headline
            opacity: row._past ? 0.55 : 1
        }
        KitText {
            width: parent.width
            visible: text !== ""
            text: row.occ.location !== undefined ? row.occ.location : ""
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }
    KitText {
        id: rep
        objectName: "repeatMark"
        visible: row.occ.recurring === true
        anchors.right: parent.right
        anchors.rightMargin: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        text: "\u21BB"          // repeating event
        font: KitTheme.callout
        color: KitTheme.tertiaryLabel
        elide: Text.ElideNone
    }

    Rectangle {
        visible: row.showSeparator
        x: KitTheme.margin
        width: parent.width - x
        y: parent.height - height
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
        onDoubleClicked: row.clicked()
        onPressAndHold: (m) => row.longPressed(m.x, m.y)
    }
}
