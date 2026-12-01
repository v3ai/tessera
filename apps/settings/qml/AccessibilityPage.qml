import QtQuick
import Tessera.Kit

// Accessibility, grouped as VISION / MOTION / PHYSICAL AND MOTOR. The visual options live one
// level down on "Display & Text Size".
Page {
    id: page
    objectName: "accessibilityPage"
    title: "Accessibility"

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Vision"
            SRow {
                objectName: "row-displayText"
                glyph: "textsize"; tint: KitTheme.blue
                title: "Display & Text Size"
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("DisplayTextPage.qml"))
            }
        }

        ListSection {
            header: "Motion"
            footer: "Replaces springs and slides with quick fades."
            SRow {
                objectName: "reduceMotion"
                glyph: "motion"; tint: KitTheme.green
                title: "Reduce Motion"
                showSwitch: true
                checked: PrefsStore.shellBool("reduceMotion", false, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setShellValue("reduceMotion", on)
            }
        }

        ListSection {
            header: "Physical and Motor"
            SRow {
                objectName: "hapticsAccessible"
                glyph: "haptics"; tint: KitTheme.pink
                title: "Vibration"
                showSwitch: true
                checked: PrefsStore.value("sound.haptics", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("sound.haptics", on)
            }
        }
    }
}
