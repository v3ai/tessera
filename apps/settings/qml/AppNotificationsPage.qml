import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "appNotificationsPage"
    largeTitle: false
    title: appName

    property string appId: ""
    property string appName: ""
    readonly property bool allowOn: AppCatalog.prefs(appId, PrefsStore.revision).allow
    readonly property bool bannersOn: AppCatalog.prefs(appId, PrefsStore.revision).banners
    readonly property bool soundsOn: AppCatalog.prefs(appId, PrefsStore.revision).sounds

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            ListRow {
                objectName: "allowRow"
                title: "Allow Notifications"
                showSwitch: true
                checked: page.allowOn
                onToggled: (on) => AppCatalog.setPref(page.appId, "allow", on)
            }
        }
        ListSection {
            header: "Alerts"
            footer: "Banners slide in at the top of the screen. Allow Notifications must be on for either to work."
            ListRow {
                objectName: "bannersRow"
                title: "Banners"
                showSwitch: true
                enabled: page.allowOn
                checked: page.bannersOn
                onToggled: (on) => AppCatalog.setPref(page.appId, "banners", on)
            }
            ListRow {
                objectName: "soundsRow"
                title: "Sounds"
                showSwitch: true
                enabled: page.allowOn
                checked: page.soundsOn
                onToggled: (on) => AppCatalog.setPref(page.appId, "sounds", on)
            }
        }
    }
}
