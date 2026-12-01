import QtQuick
import Tessera.Kit

// "Open With": the installed apps that declare the file's type (DesktopApps, the default one
// first), "Install Android App" for Android packages, and the system default (xdg-open) last.
// The page shows the result: launched(appName) / installRequested().
Sheet {
    id: sheet
    objectName: "openWithSheet"
    title: "Open With"
    detents: ["medium", "large"]

    property string path
    property var apps: []
    readonly property bool apk: path !== "" && AndroidApps.isApk(path)

    signal launched(string appName)
    signal installRequested()

    function show(p) {
        path = p
        apps = DesktopApps.appsFor(p)
        present(apps.length + (apk ? 1 : 0) > 4 ? "large" : "medium")
    }

    trailing: NavButton { text: "Cancel"; objectName: "openWithCancel"; onClicked: sheet.dismiss() }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m

        ListSection {
            visible: sheet.apk
            footer: AndroidApps.canInstall ? "" : AndroidApps.statusText
            ListRow {
                objectName: "openWithInstallApk"
                title: "Install Android App"
                iconName: "arrow-down"
                iconColor: KitTheme.green
                enabled: AndroidApps.canInstall && !AndroidApps.installing
                onClicked: {
                    sheet.dismiss()
                    sheet.installRequested()
                }
            }
        }

        ListSection {
            visible: sheet.apps.length > 0
            header: "Apps"
            Repeater {
                model: sheet.apps
                delegate: ListRow {
                    id: appRow
                    required property var modelData
                    required property int index
                    objectName: "openWithApp" + index
                    title: modelData.name
                    value: modelData.isDefault ? "Default" : ""
                    iconName: "info"                 // reserves the tile; AppIconTile covers it
                    onClicked: {
                        if (DesktopApps.launch(modelData.id, sheet.path)) {
                            FilesBackend.addRecent(sheet.path)
                            sheet.launched(modelData.name)
                        }
                        sheet.dismiss()
                    }
                    AppIconTile {
                        parent: appRow
                        x: KitTheme.margin
                        anchors.verticalCenter: parent.verticalCenter
                        name: appRow.modelData.name
                        source: appRow.modelData.iconUrl
                    }
                }
            }
        }

        ListSection {
            footer: sheet.apps.length === 0 && !sheet.apk ? "No installed app says it opens this kind of file." : ""
            ListRow {
                objectName: "openWithDefault"
                title: "Other App…"
                subtitle: "Let the system choose"
                iconName: "share"
                iconColor: KitTheme.gray
                onClicked: {
                    FilesBackend.openExternally(sheet.path)
                    sheet.launched("")
                    sheet.dismiss()
                }
            }
        }
    }
}
