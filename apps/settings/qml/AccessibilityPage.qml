import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "accessibilityPage"
    title: "Accessibility"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Motion"
            footer: "Replaces springs and slides with quick fades."+" Takes effect after the shell restarts."
            ListRow {
                objectName: "reduceMotion"
                title: "Reduce Motion"
                showSwitch: true
                checked: PrefsStore.shellBool("reduceMotion", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setShellValue("reduceMotion", on)
            }
        }

        ListSection {
            header: "Vision"
            footer: "Larger Text turns the text size up to its largest step in Display & Brightness."
            ListRow {
                objectName: "largerText"
                title: "Larger Text"
                showSwitch: true
                checked: PrefsStore.value("accessibility.largerText", false, PrefsStore.revision)
                onToggled: (on) => {
                    PrefsStore.setValue("accessibility.largerText", on)
                    PrefsStore.setValue("display.textSize", on ? 6 : 3)
                }
            }
            ListRow {
                objectName: "boldText"
                title: "Bold Text"
                showSwitch: true
                checked: PrefsStore.value("accessibility.boldText", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("accessibility.boldText", on)
            }
            ListRow {
                objectName: "reduceTransparency"
                title: "Reduce Transparency"
                showSwitch: true
                checked: PrefsStore.value("accessibility.reduceTransparency", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("accessibility.reduceTransparency", on)
            }
        }

        ListSection {
            header: "Touch"
            ListRow {
                objectName: "hapticsAccessible"
                title: "Vibration"
                showSwitch: true
                checked: PrefsStore.value("sound.haptics", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("sound.haptics", on)
            }
        }
    }
}
