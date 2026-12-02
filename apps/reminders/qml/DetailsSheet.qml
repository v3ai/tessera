import QtQuick
import Tessera.Kit
import "Dates.js" as Dates

// Details / new-reminder sheet. Edits a draft; Done writes it to the store, Cancel drops it.
//   details.open("r-1")                         edit
//   details.open("", { listId: id, flagged: true, date: someDate })   create
Sheet {
    id: sheet
    objectName: "detailsSheet"
    property string reminderId: ""
    readonly property bool editing: reminderId !== ""
    property string listId: ""
    property bool flagged: false
    property bool hasDate: false
    property bool hasTime: false
    property var day: new Date()
    property int hour: 9
    property int minute: 0
    property int priority: 0
    signal saved(string id)
    signal removed(string id)

    title: editing ? qsTr("Details") : qsTr("New Reminder")
    detents: ["medium", "large"]
    leading: NavButton {
        objectName: "detailsCancel"
        text: qsTr("Cancel")
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        objectName: "detailsDone"
        text: sheet.editing ? qsTr("Done") : qsTr("Add")
        bold: true
        enabled: titleField.text.trim() !== ""
        onClicked: sheet.commit()
    }

    ListModel { id: subModel }

    function open(id, defaults) {
        const d = defaults || {}
        reminderId = id || ""
        subModel.clear()
        if (editing) {
            const r = Reminders.get(id)
            titleField.text = r.title
            notesField.text = r.notes
            listId = r.listId
            flagged = r.flagged
            priority = r.priority
            const due = Dates.fromIso(r.due)
            hasDate = due !== null
            hasTime = hasDate && r.hasTime
            day = due ? Dates.startOfDay(due) : Dates.startOfDay(Reminders.now())
            hour = due && r.hasTime ? due.getHours() : 9
            minute = due && r.hasTime ? due.getMinutes() : 0
            for (const s of r.subtasks)
                subModel.append({ sid: s.id, stitle: s.title, sdone: s.done })
        } else {
            titleField.text = d.title || ""
            notesField.text = ""
            listId = d.listId || Reminders.defaultListId()
            flagged = d.flagged === true
            priority = 0
            hasDate = d.date !== undefined
            hasTime = false
            day = d.date ? Dates.startOfDay(d.date) : Dates.startOfDay(Reminders.now())
            hour = 9
            minute = 0
        }
        calendar.selected = hasDate ? day : null
        calendar.showMonthOf(day)
        present("large")
        if (!editing)
            Qt.callLater(titleField.forceActive)
    }

    function commit() {
        const title = titleField.text.trim()
        if (title === "")
            return
        let due = ""
        if (hasDate)
            due = Dates.toIso(new Date(day.getFullYear(), day.getMonth(), day.getDate(),
                                       hasTime ? hour : 0, hasTime ? minute : 0))
        const subs = []
        for (let i = 0; i < subModel.count; ++i) {
            const s = subModel.get(i)
            subs.push({ id: s.sid, title: s.stitle, done: s.sdone })
        }
        const patch = { title: title, notes: notesField.text, due: due, hasTime: hasDate && hasTime,
                        priority: priority, flagged: flagged, listId: listId, subtasks: subs }
        let id = reminderId
        if (editing)
            Reminders.update(id, patch)
        else
            id = Reminders.add(listId, title, patch)
        KitHaptics.notification(KitHaptics.Success)
        dismiss()
        saved(id)
    }

    function addSubtask(t) {
        const s = t.trim()
        if (s === "")
            return
        subModel.append({ sid: "", stitle: s, sdone: false })
        KitHaptics.selection()
    }
    readonly property int subtaskCount: subModel.count

    readonly property string dateSummary: {
        if (!hasDate)
            return ""
        const d = Dates.startOfDay(Reminders.now())
        const n = Math.round((day.getTime() - d.getTime()) / 86400000)
        const base = n === 0 ? qsTr("Today") : n === 1 ? qsTr("Tomorrow") : n === -1 ? qsTr("Yesterday")
                   : Qt.locale().toString(day, "ddd d MMM yyyy")
        return base
    }
    readonly property string listName: Reminders.list(listId).name || ""

    InsetGroupedList {
        id: form
        objectName: "detailsList"
        anchors.fill: parent
        topPadding: KitTheme.spacing.xs

        ListSection {
            FormRow {
                LineInput {
                    id: titleField
                    objectName: "titleField"
                    width: parent.width
                    placeholder: qsTr("Title")
                    onAccepted: input.focus = false
                }
            }
            FormRow {
                NotesInput {
                    id: notesField
                    objectName: "notesField"
                    width: parent.width
                    placeholder: qsTr("Notes")
                }
            }
        }

        ListSection {
            ListRow {
                objectName: "dateRow"
                iconName: "calendar"
                iconColor: KitTheme.red
                title: qsTr("Date")
                subtitle: sheet.dateSummary
                showSwitch: true
                checked: sheet.hasDate
                onToggled: (on) => {
                    sheet.hasDate = on
                    if (on) {
                        calendar.selected = sheet.day
                        calendar.showMonthOf(sheet.day)
                    } else {
                        sheet.hasTime = false
                    }
                }
            }
            FormRow {
                shown: sheet.hasDate
                CalendarPicker {
                    id: calendar
                    objectName: "calendar"
                    width: parent.width
                    today: Reminders.now()
                    onPicked: (d) => sheet.day = d
                }
            }
            ListRow {
                objectName: "timeRow"
                visible: sheet.hasDate
                iconName: "clock"
                iconColor: KitTheme.blue
                title: qsTr("Time")
                subtitle: sheet.hasTime ? Dates.clock(sheet.hour, sheet.minute, false) : ""
                showSwitch: true
                checked: sheet.hasTime
                onToggled: (on) => sheet.hasTime = on
            }
            FormRow {
                shown: sheet.hasDate && sheet.hasTime
                TimePicker {
                    objectName: "timePicker"
                    width: parent.width
                    hour: sheet.hour
                    minute: sheet.minute
                    onHourChanged: sheet.hour = hour
                    onMinuteChanged: sheet.minute = minute
                }
            }
        }

        ListSection {
            ListRow {
                objectName: "flagRow"
                title: qsTr("Flag")
                showSwitch: true
                checked: sheet.flagged
                onToggled: (on) => sheet.flagged = on
            }
            FormRow {
                Item {
                    width: parent.width
                    height: 52
                    KitText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Priority")
                    }
                    SegmentedControl {
                        objectName: "prioritySegments"
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 220
                        model: [qsTr("None"), "!", "!!", "!!!"]
                        currentIndex: sheet.priority
                        onActivated: (i) => sheet.priority = i
                    }
                }
            }
            ListRow {
                objectName: "listRow"
                title: qsTr("List")
                value: sheet.listName
                chevron: true
                onClicked: listPicker.present()
            }
        }

        ListSection {
            header: qsTr("Subtasks")
            Repeater {
                model: subModel
                delegate: FormRow {
                    id: subRow
                    required property int index
                    required property string stitle
                    required property bool sdone
                    inset: 0
                    objectName: "subtask" + index
                    Item {
                        width: parent.width
                        height: 48
                        CheckCircle {
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            diameter: 22
                            checked: subRow.sdone
                            tint: KitTheme.accent
                            onToggled: subModel.setProperty(subRow.index, "sdone", !subRow.sdone)
                        }
                        LineInput {
                            x: 52
                            width: parent.width - x - 44
                            height: parent.height
                            text: subRow.stitle
                            color: subRow.sdone ? KitTheme.secondaryLabel : KitTheme.label
                            onEdited: subModel.setProperty(subRow.index, "stitle", text)
                            onAccepted: input.focus = false
                        }
                        Item {
                            objectName: "subtaskRemove"
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Remove subtask")
                            anchors.right: parent.right
                            width: 44
                            height: parent.height
                            KitIcon { anchors.centerIn: parent; name: "xmark"; size: 14; strokeWidth: 2.6; color: KitTheme.tertiaryLabel }
                            MouseArea { anchors.fill: parent; onClicked: subModel.remove(subRow.index) }
                        }
                    }
                }
            }
            FormRow {
                inset: 0
                Item {
                    width: parent.width
                    height: 48
                    KitIcon {
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        name: "plus"
                        size: 20
                        strokeWidth: 2.4
                        color: KitTheme.accent
                    }
                    LineInput {
                        id: subField
                        objectName: "subtaskField"
                        x: 52
                        width: parent.width - x - KitTheme.margin
                        height: parent.height
                        placeholder: qsTr("Add Subtask")
                        enterKey: Qt.EnterKeyNext
                        onAccepted: { sheet.addSubtask(text); text = "" }
                    }
                }
            }
        }

        ListSection {
            visible: sheet.editing
            ListRow {
                objectName: "deleteRow"
                title: qsTr("Delete Reminder")
                destructive: true
                onClicked: confirmDelete.present()
            }
        }
    }

    ActionSheet {
        id: listPicker
        anchors.fill: parent
        title: qsTr("Move to List")
        actions: Reminders.lists.map(l => ({ text: l.name }))
        onTriggered: (i) => sheet.listId = Reminders.lists[i].id
    }
    ActionSheet {
        id: confirmDelete
        anchors.fill: parent
        title: qsTr("Delete this reminder?")
        actions: [{ text: qsTr("Delete Reminder"), destructive: true }]
        onTriggered: {
            const id = sheet.reminderId
            sheet.dismiss()
            Reminders.remove(id)
            sheet.removed(id)
        }
    }
}
