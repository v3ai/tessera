// STUB — Tessera.HomeScreen / HomeScreen. See ../README.md for the contract.
// Minimal: one page of app icons that launch on tap. Everything else is TODO.
import QtQuick
import Tessera.Core

Item {
    id: root

    // Emitted after an app launch was requested (for tests).
    signal launchRequested(string appId)

    // Scene rect of appId's icon if it is visible on the current page or the
    // dock, else an empty rect. The app close zoom (appswitcher) targets it via
    // Registry.object("homescreen").iconRect(appId).
    function iconRect(appId) {
        for (let i = 0; i < grid.count; ++i) {
            const cell = grid.itemAtIndex(i)
            if (cell && cell.appId === appId)
                return cell.iconItem.mapToItem(null, 0, 0, cell.iconItem.width, cell.iconItem.height)
        }
        return Qt.rect(0, 0, 0, 0)
    }
    Component.onCompleted: Registry.registerObject("homescreen", root)
    Component.onDestruction: {
        if (Registry.object("homescreen") === root)
            Registry.unregisterObject("homescreen")
    }

    GridView {
        id: grid
        anchors {
            fill: parent
            topMargin: Theme.safeArea.top + Theme.spacing.m
            leftMargin: Theme.spacing.l
            rightMargin: Theme.spacing.l
            bottomMargin: Theme.safeArea.bottom + 120
        }
        cellWidth: width / Theme.grid.columns
        cellHeight: 100
        interactive: false
        model: AppModel

        delegate: Item {
            id: cell
            required property string appId
            required property string name
            readonly property Item iconItem: icon
            width: grid.cellWidth
            height: grid.cellHeight

            AppIcon {
                id: icon
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.spacing.xs
                appId: cell.appId
                pressed: tap.pressed
            }
            ShellText {
                anchors.top: icon.bottom
                anchors.topMargin: 5
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: cell.name
                font: Theme.iconLabel
                color: Theme.onWallpaper
            }
            TapHandler {
                id: tap
                onTapped: {
                    ShellState.launchOrigin = icon.mapToItem(null, 0, 0, icon.width, icon.height)
                    ShellState.launchingAppId = cell.appId
                    root.launchRequested(cell.appId)
                    AppModel.launch(cell.appId)
                }
            }
        }
    }

    Placeholder {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom
        width: parent.width - 2 * Theme.spacing.m
        height: 92
        title: "Dock"
        note: "TODO(homescreen): pages, dock, folders, edit mode, launch zoom"
    }
}
