import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "autoLockPage"
    largeTitle: false
    title: "Auto-Lock"

    readonly property int current: PrefsStore.value("display.autoLock", 120, PrefsStore.revision)
    readonly property var options: [
        { seconds: 30, text: "30 Seconds" }, { seconds: 60, text: "1 Minute" }, { seconds: 120, text: "2 Minutes" },
        { seconds: 180, text: "3 Minutes" }, { seconds: 300, text: "5 Minutes" }, { seconds: 0, text: "Never" }
    ]

    InsetGroupedList {
        anchors.fill: parent
        ListSection {
            footer: "The screen turns off and locks after this long without a touch."
            Repeater {
                model: page.options
                delegate: ListRow {
                    required property var modelData
                    objectName: "lock-" + modelData.seconds
                    title: modelData.text
                    checkmark: page.current === modelData.seconds
                    onClicked: { PrefsStore.setValue("display.autoLock", modelData.seconds); KitHaptics.selection() }
                }
            }
        }
    }
}
