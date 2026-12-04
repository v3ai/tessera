import QtQuick
import Tessera.Kit

// Downloaded Apps: AppImages installed from Files (tools/appimage). Each row shows the app's own
// icon, version and size; swipe one (or tap Delete App) to remove it and its files.
Page {
    id: page
    objectName: "appImagesPage"
    title: "Downloaded Apps"

    property string message: ""
    Connections {
        target: AppImageService
        function onRemoved(id, ok, message) {
            page.message = ok ? "" : message
            KitHaptics.notification(ok ? KitHaptics.Success : KitHaptics.Error)
        }
    }

    InsetGroupedList {
        anchors.fill: parent

        ListSection {
            visible: AppImageService.count > 0
            footer: page.message
            Repeater {
                model: AppImageService.apps
                delegate: SwipeActions {
                    id: row
                    required property var modelData
                    objectName: "appimage-" + modelData.id
                    actions: [{ name: "delete", text: "Delete", color: KitTheme.red }]
                    onTriggered: (name) => AppImageService.remove(row.modelData.id)
                    SRow {
                        title: row.modelData.name
                        subtitle: (row.modelData.version !== "" ? "Version " + row.modelData.version + " · " : "")
                                  + SystemInfo.formatBytes(row.modelData.bytes)
                        // The app's own icon, else its initial on a green tile.
                        iconSource: row.modelData.icon !== "" ? "file://" + row.modelData.icon : ""
                        letter: row.modelData.icon !== "" ? "" : row.modelData.name.charAt(0).toUpperCase()
                        tint: KitTheme.green
                        value: AppImageService.busyId === row.modelData.id ? "Deleting…" : ""
                    }
                }
            }
        }
        EmptyState {
            visible: AppImageService.count === 0
            width: parent.width
            height: 280
            iconName: "arrow-down"
            title: "No Downloaded Apps"
            message: "Download an app as an AppImage built for ARM64 (aarch64), then tap it in Files to install it."
        }
        Hint {
            visible: AppImageService.count > 0
            mode: "plain"
            text: "Apps installed from AppImage files. Swipe an app to delete it and its files."
        }
    }
}
