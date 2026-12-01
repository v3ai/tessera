import QtQuick
import Tessera.Kit

Page {
    id: page
    objectName: "notificationsPage"
    title: "Notifications"

    readonly property var tileColors: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.red, KitTheme.purple, KitTheme.teal, KitTheme.pink, KitTheme.indigo]

    // A stable colour per app for apps without an icon file (the same app always gets the same tile).
    function tintFor(id) {
        let h = 0
        for (let i = 0; i < id.length; ++i)
            h = (h * 31 + id.charCodeAt(i)) >>> 0
        return tileColors[h % tileColors.length]
    }
    function summary(id) {
        const p = AppCatalog.prefs(id, PrefsStore.revision)
        if (!p.allow)
            return "Off"
        return p.banners ? (p.sounds ? "Banners, Sounds" : "Banners") : (p.sounds ? "Sounds" : "Quiet")
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            footer: "Previews show the text of a notification. “When Unlocked” hides it on the Lock Screen."
            MenuRow {
                objectName: "previewsRow"
                title: "Show Previews"
                choices: [{ value: "always", text: "Always" }, { value: "unlocked", text: "When Unlocked" },
                          { value: "never", text: "Never" }]
                current: PrefsStore.previewsMode(PrefsStore.revision)
                onPicked: (v) => PrefsStore.setPreviewsMode(v)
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
                    letter: modelData.name.charAt(0).toUpperCase()
                    iconSource: modelData.icon ? "file://" + modelData.icon : ""
                    tint: modelData.icon ? "transparent" : page.tintFor(modelData.id)
                    title: modelData.name
                    value: page.summary(modelData.id)
                    chevron: true
                    onClicked: page.stack.push(Qt.resolvedUrl("AppNotificationsPage.qml"), { appId: modelData.id, appName: modelData.name })
                }
            }
        }
    }
}
