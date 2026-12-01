import QtQuick
import Tessera.Kit

// General. Rows below the root list carry no icon tiles (only the root uses them).
Page {
    id: page
    objectName: "generalPage"
    title: "General"

    function push(file) { page.stack.push(Qt.resolvedUrl(file)) }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow { objectName: "row-about"; title: "About"; chevron: true; onClicked: page.push("AboutPage.qml") }
            ListRow { objectName: "row-update"; title: "Software Update"; chevron: true; onClicked: page.push("UpdatePage.qml") }
        }
        ListSection {
            ListRow { objectName: "row-storage"; title: "Storage"; chevron: true; onClicked: page.push("StoragePage.qml") }
        }
        ListSection {
            ListRow { objectName: "row-datetime"; title: "Date & Time"; chevron: true; onClicked: page.push("DateTimePage.qml") }
            ListRow { objectName: "row-keyboard"; title: "Keyboard"; chevron: true; onClicked: page.push("KeyboardPage.qml") }
            ListRow { objectName: "row-language"; title: "Language & Region"; chevron: true; onClicked: page.push("LanguagePage.qml") }
        }
        ListSection {
            ListRow { objectName: "row-reset"; title: "Transfer or Reset"; chevron: true; onClicked: page.push("ResetPage.qml") }
        }
        ListSection {
            ButtonRow {
                objectName: "row-shutdown"
                text: "Shut Down"
                onClicked: { KitHaptics.notification(KitHaptics.Warning); shutdown.present() }
            }
        }
    }

    Alert {
        id: shutdown
        objectName: "shutdownAlert"
        anchors.fill: parent
        title: "Shut down the phone?"
        message: "Calls and messages will not reach you until you turn it on again."
        actions: [{ text: "Cancel" }, { text: "Shut Down", destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) SystemInfo.powerOff() }
    }
}
