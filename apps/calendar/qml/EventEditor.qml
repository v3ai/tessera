// EventEditor - sheet to create or edit an event.
//   EventEditor { id: editor; anchors.fill: parent; onSaved: (uid) => ... }
//   editor.openNew(date)        editor.openEdit(uid)
// Declare it inside the Page that opens it (Kit overlay rule).
//
// Starts / Ends show a date pill and a time pill: the date pill expands an inline month
// calendar, the time pill hour and minute wheels. An end before the start strikes the end
// pills through in red and disables Add / Done. Cancel (or dragging the sheet down) with
// changes asks "Discard Changes" / "Keep Editing".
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
    property var repeatEnd: null            // Date (last day of the series) or null = never
    property int alertMin: -1
    property int alert2Min: -1
    property string calendarId: ""
    // "", "startDate", "startTime", "endDate", "endTime", "repeat", "endRepeat", "alert", "alert2", "calendar"
    property string expanded: ""
    readonly property color tint: KitTheme.red
    readonly property bool hasTitle: titleField.text.trim() !== ""
    readonly property bool endOk: allDay ? H.startOfDay(endDt).getTime() >= H.startOfDay(startDt).getTime()
                                         : endDt.getTime() >= startDt.getTime()
    readonly property bool valid: hasTitle && endOk
    signal saved(string uid)
    signal deleteRequested(string uid)

    property string _snapshot: ""
    property bool _closing: false

    onEndOkChanged: if (!endOk && presented) KitHaptics.notification(KitHaptics.Warning)

    function _toggle(name) {
        KitHaptics.selection()
        expanded = expanded === name ? "" : name
    }
    function _state() {
        return JSON.stringify([titleField.text, locationField.text, notesField.text, allDay, startDt.getTime(),
                               endDt.getTime(), repeatKey, repeatEnd ? repeatEnd.getTime() : 0, alertMin,
                               alert2Min, calendarId])
    }
    function hasChanges() { return _snapshot !== "" && _state() !== _snapshot }

    function openNew(date) {
        editingUid = ""
        titleText = ""
        locationText = ""
        notesText = ""
        allDay = false
        // the next whole hour on today, else 09:00; one hour long
        const now = CalendarStore.now
        const d = date ? H.startOfDay(date) : H.startOfDay(now)
        const hour = H.sameDay(d, now) ? Math.min(23, now.getHours() + 1) : 9
        startDt = new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour, 0)
        endDt = new Date(startDt.getTime() + 3600000)
        repeatKey = "none"
        rrule = ""
        repeatEnd = null
        alertMin = -1
        alert2Min = -1
        const cals = CalendarStore.calendars
        calendarId = cals.length > 0 ? cals[0].id : ""
        _open()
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
        repeatEnd = H.fromIsoDate(CalendarStore.repeatUntil(e.rrule))
        alertMin = e.alert
        alert2Min = e.alert2 !== undefined ? e.alert2 : -1
        calendarId = e.calendarId
        _open()
    }
    function _open() {
        expanded = ""
        _closing = false
        titleField.text = titleText
        locationField.text = locationText
        notesField.text = notesText
        list.contentY = -list.topMargin
        _snapshot = _state()
        present("large")
        if (editingUid === "")
            focusTimer.restart()
    }
    Timer {
        id: focusTimer
        interval: KitMotion.normal
        onTriggered: titleField.input.forceActiveFocus()
    }
    function save() {
        if (!valid)
            return
        const s = allDay ? H.startOfDay(startDt) : startDt
        const e = allDay ? H.addDays(H.startOfDay(endDt), 1) : endDt
        const rule = repeatKey === "none" ? ""
                   : repeatEnd ? CalendarStore.rruleForKey(repeatKey, rrule, H.isoDate(repeatEnd))
                               : CalendarStore.rruleForKey(repeatKey, rrule)
        const data = {
            title: titleField.text.trim(),
            location: locationField.text,
            notes: notesField.text,
            allDay: allDay,
            start: s,
            end: e,
            calendarId: calendarId,
            rrule: rule,
            alert: alertMin,
            alert2: alertMin >= 0 ? alert2Min : -1
        }
        if (editingUid !== "")
            data.uid = editingUid
        const uid = CalendarStore.saveEvent(data)
        KitHaptics.notification(KitHaptics.Success)
        _closing = true
        dismiss()
        saved(uid)
    }
    function cancel() {
        if (hasChanges()) {
            discardSheet.present()
            return
        }
        _closing = true
        dismiss()
    }
    // Dragged down with changes: come back and ask. (Kit's Sheet cannot veto a dismissal yet,
    // see docs/core-requests/kit-calendar.md; the sheet springs back from where it was let go.)
    onDismissed: {
        if (_closing || !hasChanges())
            return
        _target = "large"
        present("large")
        discardSheet.present()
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
    // date part from `day`, time from `t`
    function _withDay(t, day) {
        return new Date(day.getFullYear(), day.getMonth(), day.getDate(), t.getHours(), t.getMinutes())
    }
    function _calendarName() {
        const c = CalendarStore.calendarData(calendarId)
        return c.name ? c.name : ""
    }
    onAllDayChanged: {
        if (allDay && (expanded === "startTime" || expanded === "endTime"))
            expanded = ""
    }
    onAlertMinChanged: if (alertMin < 0) alert2Min = -1
    onRepeatKeyChanged: if (repeatKey === "none") repeatEnd = null

    leading: NavButton {
        objectName: "editorCancel"
        tint: KitTheme.red
        text: "Cancel"
        onClicked: editor.cancel()
    }
    trailing: NavButton {
        objectName: "editorSave"
        tint: KitTheme.red
        text: editor.editingUid === "" ? "Add" : "Done"
        bold: true
        enabled: editor.valid
        onClicked: editor.save()
    }

    // ---- Starts / Ends row with a date pill and a time pill
    component Pill: Rectangle {
        id: pill
        property string text
        property bool active: false
        property bool invalid: false
        property bool shown: true
        signal tapped()
        height: 34
        width: shown ? label.implicitWidth + 24 : 0
        visible: width > 0.5
        opacity: shown ? 1 : 0
        clip: true
        radius: KitTheme.radius.small + 2
        color: KitTheme.tertiaryFill
        Behavior on width { KitSpringBehavior { preset: KitMotion.smooth } }
        Behavior on opacity { KitSpringBehavior { preset: KitMotion.smooth } }
        Accessible.role: Accessible.Button
        Accessible.name: text
        KitText {
            id: label
            objectName: "pillText"
            anchors.centerIn: parent
            text: pill.text
            font.family: KitTheme.fontFamily
            font.pixelSize: KitTheme.body.pixelSize
            font.strikeout: pill.invalid
            color: pill.invalid || pill.active ? KitTheme.red : KitTheme.label
        }
        MouseArea {
            anchors.fill: parent
            onClicked: pill.tapped()
        }
    }
    component WhenRow: Item {
        id: whenRow
        property string label
        property string which                // "start" | "end"
        property var when: new Date()
        property bool invalid: false
        property bool separator: true
        width: parent ? parent.width : 320
        height: KitTheme.rowHeight
        KitText {
            x: KitTheme.margin
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: whenRow.label
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            spacing: KitTheme.spacing.s
            Pill {
                objectName: whenRow.which + "DatePill"
                text: H.shortDate(whenRow.when)
                active: editor.expanded === whenRow.which + "Date"
                invalid: whenRow.invalid
                onTapped: editor._toggle(whenRow.which + "Date")
            }
            Pill {
                objectName: whenRow.which + "TimePill"
                shown: !editor.allDay
                text: H.timeText(whenRow.when)
                active: editor.expanded === whenRow.which + "Time"
                invalid: whenRow.invalid
                onTapped: editor._toggle(whenRow.which + "Time")
            }
        }
        Rectangle {
            visible: whenRow.separator
            anchors.bottom: parent.bottom
            x: KitTheme.margin
            width: parent.width - x
            height: KitTheme.hairline
            color: KitTheme.separator
        }
    }
    component Expander: Item {
        property bool open: false
        property real openHeight: 190
        width: parent ? parent.width : 320
        height: open ? openHeight : 0
        visible: height > 0.5
        clip: true
        Behavior on height { KitSpringBehavior { preset: KitMotion.smooth } }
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
                placeholder: "Location or Video Call"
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
            WhenRow {
                objectName: "startRow"
                label: "Starts"
                which: "start"
                when: editor.startDt
            }
            Expander {
                objectName: "startCalendarHolder"
                open: editor.expanded === "startDate"
                openHeight: startCal.height
                InlineCalendar {
                    id: startCal
                    width: parent.width
                    value: editor.startDt
                    onPicked: (d) => editor._setStart(editor._withDay(editor.startDt, d))
                }
            }
            Expander {
                objectName: "startWheelHolder"
                open: editor.expanded === "startTime"
                DateTimeWheels {
                    y: 5
                    width: parent.width
                    showDate: false
                    value: editor.startDt
                    onEdited: (d) => editor._setStart(d)
                }
            }
            WhenRow {
                objectName: "endRow"
                label: "Ends"
                which: "end"
                when: editor.endDt
                invalid: !editor.endOk
                separator: editor.expanded === "endDate" || editor.expanded === "endTime"
            }
            Expander {
                objectName: "endCalendarHolder"
                open: editor.expanded === "endDate"
                openHeight: endCal.height
                InlineCalendar {
                    id: endCal
                    width: parent.width
                    value: editor.endDt
                    onPicked: (d) => editor._setEnd(editor._withDay(editor.endDt, d))
                }
            }
            Expander {
                objectName: "endWheelHolder"
                open: editor.expanded === "endTime"
                DateTimeWheels {
                    y: 5
                    width: parent.width
                    showDate: false
                    value: editor.endDt
                    onEdited: (d) => editor._setEnd(d)
                }
            }
        }
        ListSection {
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
                objectName: "endRepeatRow"
                visible: editor.repeatKey !== "none"
                title: "End Repeat"
                value: editor.repeatEnd ? H.shortDate(editor.repeatEnd) : "Never"
                chevron: editor.expanded !== "endRepeat"
                onClicked: editor._toggle("endRepeat")
            }
            ListRow {
                objectName: "endRepeat_never"
                visible: editor.expanded === "endRepeat"
                title: "Never"
                checkmark: editor.repeatEnd === null
                onClicked: {
                    KitHaptics.selection()
                    editor.repeatEnd = null
                    editor.expanded = ""
                }
            }
            ListRow {
                objectName: "endRepeat_date"
                visible: editor.expanded === "endRepeat"
                title: "On Date"
                checkmark: editor.repeatEnd !== null
                onClicked: {
                    KitHaptics.selection()
                    if (editor.repeatEnd === null)
                        editor.repeatEnd = H.addDays(H.startOfDay(editor.startDt), 30)
                }
            }
            Expander {
                objectName: "endRepeatCalendarHolder"
                open: editor.expanded === "endRepeat" && editor.repeatEnd !== null
                openHeight: repeatCal.height
                InlineCalendar {
                    id: repeatCal
                    objectName: "endRepeatCalendar"
                    width: parent.width
                    value: editor.repeatEnd !== null ? editor.repeatEnd : editor.startDt
                    onPicked: (d) => editor.repeatEnd = H.startOfDay(d)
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
            ListRow {
                objectName: "alert2Row"
                visible: editor.alertMin >= 0
                title: "Second Alert"
                value: H.alertText(editor.alert2Min)
                chevron: editor.expanded !== "alert2"
                onClicked: editor._toggle("alert2")
            }
            Repeater {
                model: editor.expanded === "alert2" ? H.ALERTS : []
                delegate: ListRow {
                    required property var modelData
                    objectName: "alert2_" + modelData.key
                    title: modelData.text
                    checkmark: editor.alert2Min === modelData.key
                    onClicked: {
                        KitHaptics.selection()
                        editor.alert2Min = modelData.key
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
                onClicked: {
                    editor._closing = true
                    editor.deleteRequested(editor.editingUid)
                }
            }
        }
    }

    ActionSheet {
        id: discardSheet
        objectName: "discardSheet"
        anchors.fill: parent
        cancelText: "Keep Editing"
        actions: [{ text: "Discard Changes", destructive: true }]
        onTriggered: (i) => {
            if (i !== 0)
                return
            editor._closing = true
            editor.dismiss()
        }
    }
}
