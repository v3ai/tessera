import QtQuick
import Tessera.Kit

// General > Date & Time. With "Set Automatically" off the clock and the zone become editable:
// an inline "Date & Time" row expands a month calendar and a time wheel below it, and "Time Zone"
// pushes a searchable list. Writes go to systemd-timedated through TimeService.
Page {
    id: page
    objectName: "dateTimePage"
    title: "Date & Time"

    readonly property bool use24h: PrefsStore.value("datetime.use24h", true, PrefsStore.revision)
    readonly property bool automatic: TimeService.ntp
    // Zone from the network (geo-IP lookup by tessera-time-sync, which reads the same key).
    readonly property bool autoZone: PrefsStore.value("datetime.autoZone", true, PrefsStore.revision)
    readonly property bool zoneEditable: !automatic || !autoZone
    readonly property string syncTitle: TimeService.syncSource === "ntp" ? "Synced via network"
                                      : TimeService.syncSource === "https" ? "Synced via network (web)"
                                      : "Network time"
    readonly property string syncValue: TimeService.syncSource === ""
        ? "Not synced yet"
        : Qt.formatTime(TimeService.lastSync, use24h ? "HH:mm" : "h:mm AP")
    property bool pickerOpen: false
    readonly property var clock: TimeService.clock
    // Built from the zone's wall-clock parts, so formatting does not depend on the process zone.
    readonly property date shown: new Date(clock.year, clock.month - 1, clock.day, clock.hour, clock.minute)

    onAutomaticChanged: if (automatic) pickerOpen = false

    function setAutomatic(on) {
        TimeService.setNtp(on)
        PrefsStore.setValue("datetime.automatic", on)
    }

    Connections {
        target: TimeService
        function onFailed(what) {
            KitHaptics.notification(KitHaptics.Error)
            failure.message = what === "timezone" ? "The time zone could not be changed."
                            : what === "ntp" ? "Automatic time could not be changed."
                            : "The clock could not be set."
            failure.present()
        }
    }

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
                showSwitch: true
                checked: page.automatic
                enabled: TimeService.available
                onToggled: (on) => page.setAutomatic(on)
            }
            ListRow {
                objectName: "syncRow"
                visible: page.automatic
                title: page.syncTitle
                value: page.syncValue
            }
        }

        ListSection {
            footer: !page.automatic ? ""
                  : page.autoZone ? "The time zone is looked up from this phone's internet address (a request to a public geo-IP service over HTTPS each time you connect). Turn it off to choose a zone yourself."
                  : "Date and time are set from the network."
            ListRow {
                objectName: "autoZone"
                visible: page.automatic
                title: "Set Time Zone Automatically"
                showSwitch: true
                checked: page.autoZone
                onToggled: (on) => PrefsStore.setValue("datetime.autoZone", on)
            }
            ListRow {
                objectName: "zoneRow"
                title: "Time Zone"
                value: TimeService.timezoneCity
                chevron: page.zoneEditable
                enabled: page.zoneEditable
                onClicked: page.stack.push(Qt.resolvedUrl("TimeZonePage.qml"))
            }
            ListRow {
                id: dateRow
                objectName: "dateTimeRow"
                visible: !page.automatic
                title: "Date & Time"
                onClicked: { page.pickerOpen = !page.pickerOpen; KitHaptics.selection() }
                Row {
                    spacing: KitTheme.spacing.s
                    Repeater {
                        model: [
                            { name: "datePill", text: Qt.formatDate(page.shown, "d MMM yyyy") },
                            { name: "timePill", text: Qt.formatTime(page.shown, page.use24h ? "HH:mm" : "h:mm AP") }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            objectName: modelData.name
                            width: pillText.implicitWidth + 2 * KitTheme.spacing.m
                            height: pillText.implicitHeight + KitTheme.spacing.s
                            radius: KitTheme.radius.small
                            color: KitTheme.tertiaryFill
                            KitText {
                                id: pillText
                                objectName: parent.modelData.name + "Text"
                                anchors.centerIn: parent
                                text: parent.modelData.text
                                color: page.pickerOpen ? KitTheme.accent : KitTheme.label
                            }
                        }
                    }
                }
            }
            Item {
                id: picker
                objectName: "dateTimePicker"
                width: parent.width
                visible: !page.automatic && height > 0.5
                clip: true
                property real reveal: page.pickerOpen ? 1 : 0
                Behavior on reveal { KitSpringBehavior { preset: KitMotion.smooth; epsilon: 0.0005 } }
                height: Math.round(pickerContent.implicitHeight * reveal)
                Column {
                    id: pickerContent
                    width: parent.width
                    opacity: picker.reveal
                    CalendarGrid {
                        objectName: "calendar"
                        width: parent.width
                        year: page.clock.year
                        month: page.clock.month
                        day: page.clock.day
                        onPicked: (y, m, d) => TimeService.setDate(y, m, d)
                    }
                    Rectangle {
                        x: KitTheme.margin
                        width: parent.width - x
                        height: KitTheme.hairline
                        color: KitTheme.separator
                    }
                    Item {
                        width: parent.width
                        height: hours.height + 2 * KitTheme.spacing.s
                        Rectangle {
                            // Selection band behind the wheels.
                            anchors.centerIn: wheels
                            width: wheels.width + 2 * KitTheme.spacing.m
                            height: hours.rowHeight
                            radius: KitTheme.radius.small
                            color: KitTheme.tertiaryFill
                        }
                        Row {
                            id: wheels
                            anchors.centerIn: parent
                            WheelColumn {
                                id: hours
                                objectName: "hourWheel"
                                width: 64
                                model: page.use24h ? 24 : 12
                                label: (i) => page.use24h ? String(i).padStart(2, "0") : String(i === 0 ? 12 : i)
                                currentIndex: page.use24h ? page.clock.hour : page.clock.hour % 12
                                onCommitted: (i) => TimeService.setTimeOfDay(page.use24h ? i : (i + (page.clock.hour >= 12 ? 12 : 0)), page.clock.minute)
                            }
                            KitText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: ":"
                                font.family: KitTheme.fontFamily
                                font.pixelSize: KitTheme.title3.pixelSize
                            }
                            WheelColumn {
                                id: minutes
                                objectName: "minuteWheel"
                                width: 64
                                model: 60
                                label: (i) => String(i).padStart(2, "0")
                                currentIndex: page.clock.minute
                                onCommitted: (i) => TimeService.setTimeOfDay(page.clock.hour, i)
                            }
                            WheelColumn {
                                objectName: "ampmWheel"
                                visible: !page.use24h
                                width: visible ? 64 : 0
                                model: 2
                                label: (i) => i === 0 ? "AM" : "PM"
                                currentIndex: page.clock.hour >= 12 ? 1 : 0
                                onCommitted: (i) => TimeService.setTimeOfDay(page.clock.hour % 12 + (i === 1 ? 12 : 0), page.clock.minute)
                            }
                        }
                    }
                }
            }
        }
    }

    Alert {
        id: failure
        objectName: "timeFailure"
        anchors.fill: parent
        title: "Date & Time"
        actions: [{ text: "OK", bold: true }]
    }
}
