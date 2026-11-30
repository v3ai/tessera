import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "notificationsPage"
    title: "Notifications"

    readonly property var palette: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.red, KitTheme.purple, KitTheme.teal, KitTheme.pink, KitTheme.indigo]

    function summary(id) {
        const p = AppCatalog.prefs(id, PrefsStore.revision)
        if (!p.allow)
            return "Off"
        return p.banners ? (p.sounds ? "Banners, Sounds" : "Banners") : (p.sounds ? "Sounds" : "Quiet")
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            footer: "Notification settings are stored per app and applied by the shell."
            ListRow {
                objectName: "previewsRow"
                title: "Show Previews"
                showSwitch: true
                checked: PrefsStore.value("notifications.previews", true, PrefsStore.revision)
                onToggled: (on) => PrefsStore.setValue("notifications.previews", on)
            }
        }

        ListSection {
            header: "Notification style"
            Repeater {
                model: AppCatalog.apps
                delegate: SRow {
                    required property var modelData
                    required property int index
                    objectName: "app-" + modelData.name
                    glyph: "bell"
                    tint: page.palette[index % page.palette.length]
                    title: modelData.name
                    value: page.summary(modelData.id)
                    chevron: true
                    onClicked: page.stack.push(Qt.resolvedUrl("AppNotificationsPage.qml"), { appId: modelData.id, appName: modelData.name })
                }
            }
        }
    }
}
