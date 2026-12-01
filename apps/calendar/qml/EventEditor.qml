// EventEditor - sheet to create or edit an event.
//   EventEditor { id: editor; anchors.fill: parent; onSaved: (uid) => ... }
//   editor.openNew(date)        editor.openEdit(uid)
// Declare it inside the Page that opens it (Kit overlay rule).
import QtQuick
import Tessera.Kit
import "CalHelpers.js" as H

Sheet {
    id: editor
    objectName: "eventEditor"
    detents: ["large"]
    title: editingUid === "" ? "New Event" : "Edit Event"
    dismissOnDimTap: false

    property string editingUid: ""
    property string titleText: ""
    property string locationText: ""
    property string notesText: ""
    property bool allDay: false
    property var startDt: new Date()
    property var endDt: new Date()
    property string repeatKey: "none"
    property string rrule: ""
    property int alertMin: -1
    property string calendarId: ""
    property string expanded: ""            // "", "start", "end", "repeat", "alert", "calendar"
    readonly property bool valid: endDt.getTime() >= startDt.getTime()
    signal saved(string uid)
    signal deleteRequested(string uid)

    function _toggle(name) {
        KitHaptics.selection()
        expanded = expanded === name ? "" : name
    }
    function openNew(date) {
        editingUid = ""
        titleText = ""
        locationText = ""
        notesText = ""
        allDay = false
        const now = CalendarStore.now
        const d = date ? H.startOfDay(date) : H.startOfDay(now)
        const hour = H.sameDay(d, now) ? Math.min(23, now.getHours() + 1) : 9
        startDt = new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour, 0)
        endDt = new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour + 1, 0)
        repeatKey = "none"
        rrule = ""
        alertMin = -1
        const cals = CalendarStore.calendars
        calendarId = cals.length > 0 ? cals[0].id : ""
        expanded = ""
        _reset()
        present("large")
    }
    function openEdit(uid) {
        const e = CalendarStore.eventData(uid)
        if (!e.uid)
            return
        editingUid = e.uid
        titleText = e.title
        locationText = e.location
        notesText = e.notes
        allDay = e.allDay
        startDt = e.start
        // all-day events store an exclusive end; the editor shows the last day
        endDt = e.allDay ? H.addDays(e.end, -1) : e.end
        rrule = e.rrule
        repeatKey = CalendarStore.repeatKey(e.rrule)
        alertMin = e.alert
        calendarId = e.calendarId
        expanded = ""
        _reset()
        present("large")
    }
    function _reset() {
        titleField.text = titleText
        locationField.text = locationText
        notesField.text = notesText
        list.contentY = -list.topMargin
    }
    function save() {
        const s = allDay ? H.startOfDay(startDt) : startDt
        let e = endDt
        if (allDay)
            e = H.addDays(H.startOfDay(endDt.getTime() < startDt.getTime() ? startDt : endDt), 1)
        else if (e.getTime() < s.getTime())
            e = new Date(s.getTime() + 3600000)
        const data = {
            title: titleField.text.trim() === "" ? "New Event" : titleField.text.trim(),
            location: locationField.text,
            notes: notesField.text,
            allDay: allDay,
            start: s,
            end: e,
            calendarId: calendarId,
            rrule: CalendarStore.rruleForKey(repeatKey, rrule),
            alert: alertMin
        }
        if (editingUid !== "")
            data.uid = editingUid
        const uid = CalendarStore.saveEvent(data)
        KitHaptics.notification(KitHaptics.Success)
        dismiss()
        saved(uid)
    }
    // Moving the start keeps the duration (the end follows).
    function _setStart(d) {
        const dur = endDt.getTime() - startDt.getTime()
        startDt = d
        endDt = new Date(d.getTime() + Math.max(0, dur))
    }
    function _setEnd(d) {
        endDt = d
    }
    function _dateText(d) {
        return allDay ? H.shortDate(d) : H.compactDate(d) + ", " + H.timeText(d)
    }
    function _calendarName() {
        const c = CalendarStore.calendarData(calendarId)
        return c.name ? c.name : ""
    }
    onAllDayChanged: {
        if (allDay) {
            // keep the end on a valid day
            if (endDt.getTime() < startDt.getTime())
                endDt = startDt
        }
    }

    leading: NavButton {
        objectName: "editorCancel"
        tint: KitTheme.red
        text: "Cancel"
        onClicked: editor.dismiss()
    }
    trailing: NavButton {
        objectName: "editorSave"
        tint: KitTheme.red
        text: editor.editingUid === "" ? "Add" : "Save"
        bold: true
        enabled: editor.valid
        onClicked: editor.save()
    }

    InsetGroupedList {
        id: list
        objectName: "editorList"
        anchors.fill: parent
        topPadding: KitTheme.spacing.xs

        ListSection {
            FieldRow {
                id: titleField
                objectName: "titleField"
                placeholder: "Title"
            }
            FieldRow {
                id: locationField
                objectName: "locationField"
                placeholder: "Location"
            }
        }
        ListSection {
            ListRow {
                objectName: "allDayRow"
                title: "All-day"
                showSwitch: true
                checked: editor.allDay
                onToggled: (on) => { editor.allDay = on }
            }
            ListRow {
                objectName: "startRow"
                title: "Starts"
                value: editor._dateText(editor.startDt)
                onClicked: editor._toggle("start")
            }
            Item {
                id: startWheelHolder
                objectName: "startWheelHolder"
                width: parent.width
                height: editor.expanded === "start" ? 190 : 0
                visible: height > 0.5
                clip: true
                Behavior on height { KitSpringBehavior { preset: KitMotion.snappy } }
                DateTimeWheels {
                    y: 5
                    width: parent.width
                    allDay: editor.allDay
                    value: editor.startDt
                    onEdited: (d) => editor._setStart(d)
                }
            }
            ListRow {
                objectName: "endRow"
                title: "Ends"
                value: editor._dateText(editor.endDt)
                onClicked: editor._toggle("end")
            }
            Item {
                id: endWheelHolder
                objectName: "endWheelHolder"
                width: parent.width
                height: editor.expanded === "end" ? 190 : 0
                visible: height > 0.5
                clip: true
                Behavior on height { KitSpringBehavior { preset: KitMotion.snappy } }
                DateTimeWheels {
                    y: 5
                    width: parent.width
                    allDay: editor.allDay
                    value: editor.endDt
                    onEdited: (d) => editor._setEnd(d)
                }
            }
            ListRow {
                objectName: "repeatRow"
                title: "Repeat"
                value: H.repeatText(editor.repeatKey)
                chevron: editor.expanded !== "repeat"
                onClicked: editor._toggle("repeat")
            }
            Repeater {
                model: editor.expanded === "repeat" ? H.REPEATS : []
                delegate: ListRow {
                    required property var modelData
                    objectName: "repeat_" + modelData.key
                    title: modelData.text
                    checkmark: editor.repeatKey === modelData.key
                    onClicked: {
                        KitHaptics.selection()
                        editor.repeatKey = modelData.key
                        editor.expanded = ""
                    }
                }
            }
            ListRow {
                objectName: "alertRow"
                title: "Alert"
                value: H.alertText(editor.alertMin)
                chevron: editor.expanded !== "alert"
                onClicked: editor._toggle("alert")
            }
            Repeater {
                model: editor.expanded === "alert" ? H.ALERTS : []
                delegate: ListRow {
                    required property var modelData
                    objectName: "alert_" + modelData.key
                    title: modelData.text
                    checkmark: editor.alertMin === modelData.key
                    onClicked: {
                        KitHaptics.selection()
                        editor.alertMin = modelData.key
                        editor.expanded = ""
                    }
                }
            }
        }
        ListSection {
            ListRow {
                objectName: "calendarRow"
                title: "Calendar"
                value: editor._calendarName()
                chevron: editor.expanded !== "calendar"
                onClicked: editor._toggle("calendar")
                Rectangle {
                    width: 12
                    height: 12
                    radius: 6
                    color: CalendarStore.calendarData(editor.calendarId).color || KitTheme.accent
                }
            }
            Repeater {
                model: editor.expanded === "calendar" ? CalendarStore.calendars : []
                delegate: ListRow {
                    required property var modelData
                    objectName: "calendar_" + modelData.id
                    title: modelData.name
                    checkmark: editor.calendarId === modelData.id
                    onClicked: {
                        KitHaptics.selection()
                        editor.calendarId = modelData.id
                        editor.expanded = ""
                    }
                    Rectangle {
                        width: 12
                        height: 12
                        radius: 6
                        color: modelData.color
                    }
                }
            }
        }
        ListSection {
            FieldRow {
                id: notesField
                objectName: "notesField"
                multiline: true
                placeholder: "Notes"
            }
        }
        ListSection {
            visible: editor.editingUid !== ""
            ListRow {
                objectName: "editorDelete"
                title: "Delete Event"
                destructive: true
                onClicked: editor.deleteRequested(editor.editingUid)
            }
        }
    }
}
