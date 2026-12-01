import QtQuick
import Tessera.Kit

// General > Transfer or Reset. "Reset All Settings" puts every preference back to its default and
// keeps data: the passcode, wallpapers, language, apps and files stay. Erasing everything needs a
// shell-side flow (P2) and is not offered yet.
Page {
    id: page
    objectName: "resetPage"
    title: "Transfer or Reset"

    // Groups of settings.json this app owns the defaults of.
    readonly property var groups: ["display", "accessibility", "sound", "focus", "home", "notifications", "keyboard", "datetime"]

    function resetAll() {
        for (const g of groups)
            PrefsStore.remove(g)
        PrefsStore.setShellValue("reduceMotion", false)
        PrefsStore.setShellValue("lowPowerMode", false)
        PrefsStore.setShellValue("appearanceMode", "light")
        PrefsStore.setShellValue("darkMode", false)
        KitHaptics.notification(KitHaptics.Success)
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            footer: "Display, sound, notification, keyboard and accessibility settings return to their defaults. Your passcode, wallpapers, apps and files are kept."
            ButtonRow {
                objectName: "resetAllRow"
                text: "Reset All Settings"
                onClicked: {
                    KitHaptics.notification(KitHaptics.Warning)
                    confirm.present()
                }
            }
        }
    }

    ActionSheet {
        id: confirm
        objectName: "resetConfirm"
        anchors.fill: parent
        title: "Reset all settings?"
        message: "This cannot be undone."
        actions: [{ text: "Reset All Settings", destructive: true }]
        onTriggered: (i) => page.resetAll()
    }
}
