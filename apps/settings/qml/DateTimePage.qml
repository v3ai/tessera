import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "dateTimePage"
    title: "Date & Time"

    readonly property bool use24h: PrefsStore.value("datetime.use24h", true, PrefsStore.revision)
    readonly property bool automatic: PrefsStore.value("datetime.automatic", true, PrefsStore.revision)

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "use24h"
                title: "24-Hour Time"
                showSwitch: true
                checked: page.use24h
                onToggled: (on) => PrefsStore.setValue("datetime.use24h", on)
            }
            ListRow {
                objectName: "autoTime"
                title: "Set Automatically"
                subtitle: "Use the network to set the date, time and time zone."
                showSwitch: true
                checked: page.automatic
                onToggled: (on) => PrefsStore.setValue("datetime.automatic", on)
            }
        }

        ListSection {
            header: "Current"
            ListRow { objectName: "timeRow"; title: "Time"; value: Qt.formatDateTime(SystemInfo.now, page.use24h ? "HH:mm" : "h:mm AP"); selectable: false }
            ListRow { objectName: "dateRow"; title: "Date"; value: Qt.formatDateTime(SystemInfo.now, "ddd d MMM yyyy"); selectable: false }
            ListRow { objectName: "zoneRow"; title: "Time Zone"; value: SystemInfo.timeZone; selectable: false }
        }
    }
}
