// STUB — Tessera.AppLibrary / AppLibrary. See ../README.md for the contract.
// Embedded by the home screen as its last page.
import QtQuick
import Tessera.Core

Item {
    id: root
    // Emitted when the user picks an app (the library also calls AppModel.launch()).
    signal launchRequested(string appId)

    Placeholder {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.margin
        height: 160
        title: "App Library"
        note: "TODO(applibrary): search field, category folders, alphabetical list"
    }
}
