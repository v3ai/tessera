// EventPage - detail of one event (opened from any view); Edit opens the editor sheet.
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Page {
    id: page
    objectName: "eventPage"
    property string uid: ""
    property var occStart: new Date()       // the occurrence that was tapped (matters for recurring events)
    property var ev: ({})
    property bool _gone: false

    title: "Event"
    largeTitle: false

    function reload() {
        const e = CalendarStore.eventData(uid)
        if (!e.uid) {
            if (!_gone && stack) {
                _gone = true
                Qt.callLater(function () { if (stack && stack.currentPage === page) stack.pop() })
            }
            return
        }
        ev = e
    }
    Component.onCompleted: reload()
    Connections {
        target: CalendarStore
        function onRevisionChanged() { page.reload() }
    }

    readonly property bool recurring: ev.rrule !== undefined && ev.rrule !== ""
    readonly property var calInfo: ev.calendarId ? CalendarStore.calendarData(ev.calendarId) : ({})
    readonly property color accentColor: calInfo.color ? calInfo.color : KitTheme.accent
    readonly property int _spanDays: ev.allDay ? Math.round((ev.end - ev.start) / 86400000) : 0

    function whenText() {
        if (!ev.start)
            return ""
        const s = occStart
        if (ev.allDay) {
            const last = H.addDays(s, Math.max(0, _spanDays - 1))
            return _spanDays > 1 ? H.fullDate(s) + " – " + H.fullDate(last) : H.fullDate(s)
        }
        const dur = ev.end.getTime() - ev.start.getTime()
        const e = new Date(s.getTime() + dur)
        if (H.sameDay(s, e))
            return H.fullDate(s)
        return H.fullDate(s) + " – " + H.fullDate(e)
    }
    function timeText() {
        if (!ev.start)
            return ""
        if (ev.allDay)
            return "all-day"
        const dur = ev.end.getTime() - ev.start.getTime()
        const s = occStart
        const e = new Date(s.getTime() + dur)
        return dur === 0 ? H.timeText(s) : H.timeText(s) + " – " + H.timeText(e)
    }

    trailing: NavButton {
        objectName: "editButton"
        tint: KitTheme.red
        text: "Edit"
        onClicked: editor.openEdit(page.uid)
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.s

        ListSection {
            Item {
                id: head
                objectName: "eventHead"
                width: parent.width
                height: headCol.height + 32
                Rectangle {
                    x: KitTheme.margin
                    y: 16
                    width: 5
                    height: headCol.height
                    radius: 2.5
                    color: page.accentColor
                }
                Column {
                    id: headCol
                    x: KitTheme.margin + 17
                    y: 16
                    width: parent.width - x - KitTheme.margin
                    spacing: KitTheme.spacing.xs
                    KitText {
                        objectName: "detailTitle"
                        width: parent.width
                        text: page.ev.title ? page.ev.title : "New Event"
                        font: KitTheme.title2
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    KitText {
                        objectName: "detailWhen"
                        width: parent.width
                        text: page.whenText()
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    KitText {
                        objectName: "detailTime"
                        width: parent.width
                        text: page.timeText()
                        font: KitTheme.subheadline
                        color: KitTheme.secondaryLabel
                    }
                }
            }
        }
        ListSection {
            ListRow {
                objectName: "detailLocation"
                visible: page.ev.location !== undefined && page.ev.location !== ""
                iconName: "globe"
                iconColor: KitTheme.teal
                title: page.ev.location ? page.ev.location : ""
            }
            ListRow {
                objectName: "detailRepeat"
                iconName: "refresh"
                iconColor: KitTheme.indigo
                title: "Repeat"
                value: page.ev.rrule !== undefined ? H.repeatText(CalendarStore.repeatKey(page.ev.rrule)) : ""
            }
            ListRow {
                objectName: "detailAlert"
                iconName: "bell"
                iconColor: KitTheme.orange
                title: "Alert"
                value: page.ev.alert !== undefined ? H.alertText(page.ev.alert) : ""
            }
            ListRow {
                objectName: "detailCalendar"
                iconName: "calendar"
                iconColor: page.accentColor
                title: "Calendar"
                value: page.calInfo.name ? page.calInfo.name : ""
            }
        }
        ListSection {
            visible: page.ev.notes !== undefined && page.ev.notes !== ""
            header: "Notes"
            Item {
                width: parent.width
                height: notesText.implicitHeight + 24
                KitText {
                    id: notesText
                    objectName: "detailNotes"
                    x: KitTheme.margin
                    y: 12
                    width: parent.width - 2 * KitTheme.margin
                    text: page.ev.notes ? page.ev.notes : ""
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                }
            }
        }
        ListSection {
            ListRow {
                objectName: "detailDelete"
                title: "Delete Event"
                destructive: true
                onClicked: page.askDelete()
            }
        }
    }

    function askDelete() {
        if (recurring)
            recurringDelete.present()
        else
            plainDelete.present()
    }

    EventEditor {
        id: editor
        anchors.fill: parent
        onDeleteRequested: { editor.dismiss(); Qt.callLater(page.askDelete) }
    }
    ActionSheet {
        id: plainDelete
        objectName: "plainDelete"
        anchors.fill: parent
        title: "Delete this event?"
        actions: [{ text: "Delete Event", destructive: true }]
        onTriggered: (i) => { KitHaptics.notification(KitHaptics.Warning); CalendarStore.deleteEvent(page.uid) }
    }
    ActionSheet {
        id: recurringDelete
        objectName: "recurringDelete"
        anchors.fill: parent
        title: "This is a repeating event"
        actions: [{ text: "Delete This Event Only", destructive: true },
                  { text: "Delete This and Future Events", destructive: true },
                  { text: "Delete All Events", destructive: true }]
        onTriggered: (i) => {
            KitHaptics.notification(KitHaptics.Warning)
            if (i === 0) CalendarStore.deleteOccurrence(page.uid, page.occStart)
            else if (i === 1) CalendarStore.deleteFrom(page.uid, page.occStart)
            else CalendarStore.deleteEvent(page.uid)
        }
    }
}
