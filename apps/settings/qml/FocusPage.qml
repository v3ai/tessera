import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "focusPage"
    title: "Focus"

    readonly property bool dnd: PrefsStore.shellBool("doNotDisturb", false, PrefsStore.revision)
    readonly property bool scheduled: PrefsStore.value("focus.scheduled", false, PrefsStore.revision)
    readonly property int fromHour: PrefsStore.value("focus.fromHour", 22, PrefsStore.revision)
    readonly property int toHour: PrefsStore.value("focus.toHour", 7, PrefsStore.revision)
    readonly property int allowCalls: PrefsStore.value("focus.allowCalls", 1, PrefsStore.revision)

    function hour(h) { return (h < 10 ? "0" : "") + h + ":00" }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            footer: "Silences calls, alerts and notifications. The moon appears in the status bar while it is on."+" Takes effect after the shell restarts."
            SRow {
                objectName: "dndToggle"
                glyph: "moon"; tint: KitTheme.indigo
                title: "Do Not Disturb"
                showSwitch: true
                checked: page.dnd
                onToggled: (on) => { PrefsStore.setShellValue("doNotDisturb", on); KitHaptics.selection() }
            }
        }

        ListSection {
            header: "Schedule"
            footer: "When scheduled, Do Not Disturb turns on and off by itself at these times."
            ListRow {
                objectName: "scheduleToggle"
                title: "Scheduled"
                showSwitch: true
                checked: page.scheduled
                onToggled: (on) => PrefsStore.setValue("focus.scheduled", on)
            }
            ListRow {
                visible: page.scheduled
                title: "From"
                value: page.hour(page.fromHour)
                selectable: false
                Stepper {
                    objectName: "fromStepper"
                    from: 0; to: 23
                    value: page.fromHour
                    onValueModified: PrefsStore.setValue("focus.fromHour", value)
                }
            }
            ListRow {
                visible: page.scheduled
                title: "To"
                value: page.hour(page.toHour)
                selectable: false
                Stepper {
                    objectName: "toStepper"
                    from: 0; to: 23
                    value: page.toHour
                    onValueModified: PrefsStore.setValue("focus.toHour", value)
                }
            }
        }

        ListSection {
            header: "Allow calls from"
            footer: "Calls from allowed people still ring while Do Not Disturb is on."
            Item {
                width: parent.width
                height: 52
                SegmentedControl {
                    objectName: "allowCallsSegments"
                    anchors.centerIn: parent
                    width: parent.width - 2 * KitTheme.margin
                    model: ["Everyone", "Favorites", "No one"]
                    currentIndex: page.allowCalls
                    onActivated: (i) => PrefsStore.setValue("focus.allowCalls", i)
                }
            }
            ListRow {
                objectName: "repeatCalls"
                title: "Repeated Calls"
                subtitle: "A second call from the same person within three minutes is not silenced."
                showSwitch: true
                checked: PrefsStore.value("focus.repeatCalls", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("focus.repeatCalls", on)
            }
        }
    }
}
