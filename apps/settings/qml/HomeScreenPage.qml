import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "homeScreenPage"
    title: "Home Screen"

    readonly property string iconStyle: PrefsStore.value("homescreen.iconStyle", "default", PrefsStore.revision)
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
            MenuRow {
                objectName: "iconStyleRow"
                title: "Style"
                choices: [{ value: "default", text: "Default" }, { value: "dark", text: "Dark" },
                          { value: "auto", text: "Automatic" }, { value: "tinted", text: "Tinted" }]
                current: page.iconStyle === "light" ? "default" : page.iconStyle
                onPicked: (v) => PrefsStore.setValue("homescreen.iconStyle", v)
            }
            ListRow {
                objectName: "iconTintRow"
                visible: page.iconStyle === "tinted"
                title: "Color"
                selectable: false
                Slider {
                    id: hue
                    objectName: "iconTintSlider"
                    width: 200
                    from: 0
                    to: 359
                    value: PrefsStore.value("homescreen.iconTint", 210, PrefsStore.revision)
                    tint: Qt.hsva(hue.value / 360, 0.59, 1, 1)
                    onReleased: PrefsStore.setValue("homescreen.iconTint", Math.round(hue.value))
                }
            }
            ListRow {
                objectName: "iconPackRow"
                title: "Icon Pack"
                value: IconPackService.currentName
                chevron: true
                onClicked: page.stack.push(Qt.resolvedUrl("IconPacksPage.qml"))
            }
        }

        ListSection {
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
