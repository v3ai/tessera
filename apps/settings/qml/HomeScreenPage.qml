import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "homeScreenPage"
    title: "Home Screen"

    readonly property string newApps: PrefsStore.value("home.newApps", "home", PrefsStore.revision)

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            header: "Newly downloaded apps"
            ListRow {
                objectName: "newAppsHome"
                title: "Add to Home Screen"
                checkmark: page.newApps === "home"
                onClicked: { PrefsStore.setValue("home.newApps", "home"); KitHaptics.selection() }
            }
            ListRow {
                objectName: "newAppsLibrary"
                title: "App Library Only"
                checkmark: page.newApps === "library"
                onClicked: { PrefsStore.setValue("home.newApps", "library"); KitHaptics.selection() }
            }
        }

        ListSection {
            header: "Icons"
            footer: "Labels and badges apply to the Home Screen and the dock."
            ListRow {
                objectName: "showLabels"
                title: "Show App Names"
                showSwitch: true
                checked: PrefsStore.value("home.labels", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("home.labels", on)
            }
            ListRow {
                objectName: "showBadges"
                title: "Show Badges"
                showSwitch: true
                checked: PrefsStore.value("home.badges", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("home.badges", on)
            }
        }

        ListSection {
            header: "Search"
            ListRow {
                objectName: "suggestions"
                title: "Show Suggestions"
                showSwitch: true
                checked: PrefsStore.value("home.suggestions", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("home.suggestions", on)
            }
            ListRow {
                objectName: "clearUsage"
                title: "Reset Launch History"
                destructive: true
                onClicked: resetAlert.present()
            }
        }
    }

    Alert {
        id: resetAlert
        objectName: "resetAlert"
        anchors.fill: parent
        title: "Reset launch history?"
        message: "Suggestions start over and learn from how you use the phone."
        actions: [{ text: "Cancel" }, { text: "Reset", destructive: true, bold: true }]
        onTriggered: (i) => { if (i === 1) PrefsStore.remove("usage") }
    }
}
