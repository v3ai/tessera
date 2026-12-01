import QtQuick
import Tessera.Kit
import "Fmt.js" as Fmt

Page {
    id: page
    objectName: "alarmsPage"
    title: "Alarms"

    readonly property var alarms: AlarmManager.alarms
    readonly property bool use24h: ClockCore.use24h
    property var _menuAlarm: null

    // The list model mirrors AlarmManager.alarms by id, so toggling or editing one alarm updates its
    // row in place (knob animation, open swipe) instead of rebuilding every row.
    ListModel { id: alarmModel }
    function _fields(a) {
        return { alarmId: a.id, hour: a.hour, minute: a.minute, label: a.label || "", on: !!a.enabled,
                 daysCsv: (a.days || []).join(",") }
    }
    function syncModel() {
        const list = AlarmManager.alarms
        for (let i = 0; i < list.length; ++i) {
            const f = _fields(list[i])
            let at = -1
            for (let j = i; j < alarmModel.count; ++j)
                if (alarmModel.get(j).alarmId === f.alarmId) { at = j; break }
            if (at < 0)
                alarmModel.insert(i, f)
            else {
                if (at !== i)
                    alarmModel.move(at, i, 1)
                alarmModel.set(i, f)
            }
        }
        while (alarmModel.count > list.length)
            alarmModel.remove(alarmModel.count - 1)
    }
    Component.onCompleted: syncModel()
    Connections {
        target: AlarmManager
        function onAlarmsChanged() { page.syncModel() }
    }

    function nextText() {
        const next = AlarmManager.nextFireMs
        if (next <= 0)
            return "No alarm set"
        return "Next alarm in " + Fmt.until(next - ClockCore.now)
    }

    trailing: NavButton {
        objectName: "addAlarm"
        tint: KitTheme.orange
        iconName: "plus"
        onClicked: editor.openNew()
    }

    InsetGroupedList {
        id: list
        anchors.fill: parent
        visible: page.alarms.length > 0

        Item {
            width: list.width
            height: 34
            KitText {
                objectName: "nextAlarmText"
                x: KitTheme.margin + KitTheme.spacing.l
                anchors.verticalCenter: parent.verticalCenter
                text: page.nextText()
                font: KitTheme.subheadline
                color: KitTheme.secondaryLabel
            }
        }

        ListSection {
            Repeater {
                model: alarmModel
                delegate: SwipeActions {
                    id: swipe
                    required property string alarmId
                    required property int hour
                    required property int minute
                    required property string label
                    required property bool on
                    required property string daysCsv
                    objectName: "alarmSwipe_" + alarmId
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => {
                        KitHaptics.impact(KitHaptics.Medium)
                        AlarmManager.removeAlarm(swipe.alarmId)
                    }
                    AlarmRow {
                        objectName: "alarmRow_" + swipe.alarmId
                        readonly property var t: Fmt.clockText(swipe.hour, swipe.minute, page.use24h)
                        timeText: t.text
                        suffix: t.suffix
                        label: swipe.label
                        repeat: ClockCore.repeatLabel(swipe.daysCsv === "" ? [] : swipe.daysCsv.split(",").map(Number))
                        checked: swipe.on
                        onToggled: (on) => AlarmManager.setEnabled(swipe.alarmId, on)
                        onClicked: editor.openFor(AlarmManager.alarm(swipe.alarmId))
                        onLongPressed: (x, y) => {
                            page._menuAlarm = AlarmManager.alarm(swipe.alarmId)
                            menu.popupFrom(this, x, y)
                        }
                    }
                }
            }
        }
    }

    EmptyState {
        visible: page.alarms.length === 0
        x: 0
        y: page.headerHeight
        width: parent.width
        height: parent.height - page.headerHeight
        iconName: "bell"
        title: "No alarms"
        message: "Tap + to add one. Alarms ring even when the screen is off."
        actionText: "Add alarm"
        onAction: editor.openNew()
    }

    AlarmEditor {
        id: editor
        anchors.fill: parent
    }

    ContextMenu {
        id: menu
        objectName: "alarmMenu"
        anchors.fill: parent
        items: [{ text: "Edit", icon: "pencil" }, { text: "Duplicate", icon: "copy" }, { text: "Delete", icon: "trash", destructive: true }]
        onTriggered: (i) => {
            const a = page._menuAlarm
            if (!a)
                return
            if (i === 0)
                editor.openFor(a)
            else if (i === 1)
                AlarmManager.addAlarm({ hour: a.hour, minute: a.minute, days: a.days, label: a.label, snooze: a.snooze, enabled: false })
            else
                AlarmManager.removeAlarm(a.id)
        }
    }
}
