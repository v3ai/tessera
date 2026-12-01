// AlarmEditor - sheet to add or edit an alarm: wheel time picker, repeat days, label, snooze.
//   AlarmEditor { id: editor; anchors.fill: parent }
//   editor.openNew()  /  editor.openFor(alarmMap)
import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Sheet {
    id: sheet
    objectName: "alarmEditor"
    title: sheet.alarmId === "" ? "Add Alarm" : "Edit Alarm"
    detents: ["large"]

    property string alarmId: ""
    property int hour: 7
    property int minute: 0
    property var days: []
    property string label: ""
    property bool snooze: true
    property bool _loading: false

    signal saved(string id)
    signal deleted(string id)

    function openNew() {
        _load({ id: "", hour: 7, minute: 0, days: [], label: "", snooze: true })
    }
    function openFor(a) {
        _load(a)
    }
    function _load(a) {
        _loading = true
        alarmId = a.id
        hour = a.hour
        minute = a.minute
        days = (a.days || []).slice()
        label = a.label || ""
        snooze = a.snooze !== false
        labelInput.text = label
        _loading = false
        picker.hour = hour
        picker.minute = minute
        picker.use24h = ClockCore.use24h
        present("large")
    }
    function toggleDay(d) {
        const i = days.indexOf(d)
        const next = days.slice()
        if (i >= 0)
            next.splice(i, 1)
        else
            next.push(d)
        next.sort()
        days = next
    }
    function save() {
        const a = { hour: hour, minute: minute, days: days, label: label.trim(), snooze: snooze }
        if (alarmId === "") {
            a.enabled = true
            alarmId = AlarmManager.addAlarm(a)
        } else {
            a.id = alarmId
            a.enabled = true
            AlarmManager.updateAlarm(a)
        }
        KitHaptics.notification(KitHaptics.Success)
        saved(alarmId)
        dismiss()
    }

    leading: NavButton {
        objectName: "editorCancel"
        tint: KitTheme.orange
        text: "Cancel"
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        objectName: "editorSave"
        tint: KitTheme.orange
        text: "Save"
        bold: true
        onClicked: sheet.save()
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: 0

        ListSection {
            TimePicker {
                id: picker
                objectName: "editorPicker"
                width: parent.width
                height: 188
                onEdited: { sheet.hour = hour; sheet.minute = minute }
            }
        }

        ListSection {
            ListRow {
                title: "Repeat"
                value: ClockCore.repeatLabel(sheet.days)
                selectable: false
            }
            Item {
                width: parent.width
                height: 64
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    Repeater {
                        model: 7
                        delegate: Item {
                            id: chip
                            required property int index
                            readonly property int day: index + 1
                            readonly property bool on: sheet.days.indexOf(day) >= 0
                            objectName: "dayChip" + day
                            width: 40
                            height: 40
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: chip.on ? KitTheme.orange : KitTheme.tertiaryFill
                                scale: chipArea.pressed ? 0.9 : 1
                                Behavior on color { ColorAnimation { duration: KitMotion.fast } }
                                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
                            }
                            KitText {
                                anchors.centerIn: parent
                                text: Fmt.dayLetters[chip.day]
                                font.family: KitTheme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                color: chip.on ? "#FFFFFF" : KitTheme.label
                            }
                            MouseArea {
                                id: chipArea
                                anchors.fill: parent
                                onClicked: { KitHaptics.selection(); sheet.toggleDay(chip.day) }
                            }
                        }
                    }
                }
            }
        }

        ListSection {
            Item {
                width: parent.width
                height: KitTheme.rowHeight
                KitText {
                    x: KitTheme.margin
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Label"
                }
                TextInput {
                    id: labelInput
                    objectName: "labelInput"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 110
                    width: parent.width - x - KitTheme.margin
                    horizontalAlignment: TextInput.AlignRight
                    font: KitTheme.body
                    color: KitTheme.secondaryLabel
                    selectionColor: Qt.alpha(KitTheme.orange, 0.4)
                    clip: true
                    maximumLength: 40
                    onTextEdited: sheet.label = text
                    KitText {
                        visible: !labelInput.text && !labelInput.activeFocus
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignRight
                        text: "Alarm"
                        color: KitTheme.tertiaryLabel
                    }
                }
            }
            ListRow {
                objectName: "snoozeRow"
                title: "Snooze"
                showSwitch: true
                checked: sheet.snooze
                onToggled: sheet.snooze = checked
            }
        }

        ListSection {
            visible: sheet.alarmId !== ""
            ListRow {
                objectName: "deleteAlarm"
                title: "Delete Alarm"
                destructive: true
                onClicked: {
                    const id = sheet.alarmId
                    KitHaptics.notification(KitHaptics.Warning)
                    sheet.dismiss()
                    AlarmManager.removeAlarm(id)
                    sheet.deleted(id)
                }
            }
        }
    }
}
