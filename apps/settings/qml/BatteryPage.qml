import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "batteryPage"
    title: "Battery"

    readonly property bool lowPower: PrefsStore.shellBool("lowPowerMode", false, PrefsStore.revision)
    readonly property int level: SystemInfo.batteryLevel
    // Placeholder history: real per-app usage needs a power-accounting service the shell does not offer yet.
    readonly property var history: [34, 40, 52, 61, 48, 30, 22, 38, 55, 70, 64, 45, 36, 28, 33, 49, 58, 42, 31, 26, 35, 47, 51, 39]

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            Item {
                width: parent.width
                height: 120
                Column {
                    anchors.centerIn: parent
                    spacing: KitTheme.spacing.s
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: KitTheme.spacing.m
                        Rectangle {
                            id: shell
                            objectName: "batteryGauge"
                            width: 64; height: 30; radius: 8
                            color: "transparent"
                            border.width: 2.5
                            border.color: KitTheme.tertiaryLabel
                            anchors.verticalCenter: parent.verticalCenter
                            Rectangle {
                                x: 4; y: 4
                                height: parent.height - 8
                                width: Math.max(6, (parent.width - 8) * page.level / 100)
                                radius: 4.5
                                color: page.lowPower ? KitTheme.yellow : (page.level <= 20 && !SystemInfo.charging ? KitTheme.red : KitTheme.green)
                            }
                            Rectangle { x: parent.width + 1.5; anchors.verticalCenter: parent.verticalCenter; width: 3.5; height: 11; radius: 1.75; color: KitTheme.tertiaryLabel }
                        }
                        KitText {
                            objectName: "batteryPercent"
                            anchors.verticalCenter: parent.verticalCenter
                            text: SystemInfo.batteryPresent ? page.level + "%" : "No battery"
                            font: KitTheme.title1
                        }
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: !SystemInfo.batteryPresent ? "" : (SystemInfo.charging ? "Charging" : (page.lowPower ? "Low Power Mode is on" : "On battery"))
                        color: KitTheme.secondaryLabel
                    }
                }
            }
        }

        ListSection {
            footer: "Low Power Mode lowers brightness limits and background activity until the next full charge."
            ListRow {
                objectName: "lowPowerToggle"
                title: "Low Power Mode"
                showSwitch: true
                checked: page.lowPower
                onToggled: (on) => { PrefsStore.setShellValue("lowPowerMode", on); KitHaptics.selection() }
            }
        }

        ListSection {
            footer: "Keeps a blank app process waiting so apps open faster. It uses some memory and a little battery; turn it off on a phone that runs low on memory."
            ListRow {
                objectName: "appsPrewarm"
                title: "Keep Apps Ready"
                showSwitch: true
                checked: PrefsStore.value("apps.prewarm", true, PrefsStore.revision)
                onToggled: (on) => { PrefsStore.setValue("apps.prewarm", on); KitHaptics.selection() }
            }
        }

        ListSection {
            header: "Last 24 hours"
            footer: "Per-app battery usage will appear here once the system reports it."
            Item {
                width: parent.width
                height: 130
                Row {
                    x: KitTheme.margin
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 26
                    spacing: 3
                    Repeater {
                        model: page.history
                        delegate: Rectangle {
                            required property int modelData
                            required property int index
                            width: (parent.parent.width - 2 * KitTheme.margin - 23 * 3) / 24
                            height: Math.max(3, 0.8 * modelData)
                            anchors.bottom: parent.bottom
                            radius: 2
                            color: index === 23 ? KitTheme.green : KitTheme.fill
                        }
                    }
                }
                KitText { x: KitTheme.margin; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; text: "24 h ago"; font: KitTheme.caption1; color: KitTheme.secondaryLabel }
                KitText { anchors.right: parent.right; anchors.rightMargin: KitTheme.margin; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; text: "Now"; font: KitTheme.caption1; color: KitTheme.secondaryLabel }
            }
        }
    }
}
