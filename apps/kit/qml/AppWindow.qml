// AppWindow - root of every Tessera app's Main.qml.
//
//   import Tessera.Kit
//   AppWindow {
//       title: "Notes"
//       NavigationStack { anchors.fill: parent; initialItem: rootPage }
//   }
//
// The compositor decides the real size (393 x 807 pt on the reference phone: below the
// status bar, running under the home indicator); the defaults here are for desktop runs.
// Children are placed in `contentRoot` (an Item filling the window). `overlay` is a second layer
// above it: Sheet, ActionSheet, Alert and ContextMenu move themselves into it while presented,
// so they can be declared inside any Page and still cover the nav bar.
import QtQuick
import QtQuick.Window

Window {
    id: win
    width: 393
    height: 807
    visible: true
    color: KitTheme.background
    default property alias content: contentRootItem.data
    readonly property Item contentRoot: contentRootItem
    readonly property Item overlay: overlayItem
    // Bottom inset of the home indicator; keep tappable content above it.
    readonly property real safeBottom: KitTheme.safeBottom

    Item {
        id: contentRootItem
        anchors.fill: parent
    }

    Item {
        id: overlayItem
        objectName: "overlayLayer"
        anchors.fill: parent
        z: 10000
    }
}
