// AppWindow - root of every Tessera app's Main.qml.
//
//   import Tessera.Kit
//   AppWindow {
//       title: "Notes"
//       NavigationStack { anchors.fill: parent; initialItem: rootPage }
//   }
//
// The compositor decides the real size. Under the shell a Kit app is edge to edge: the window
// covers the whole screen (393 x 851 pt on the reference phone), the status bar floats over its
// top and the home indicator over its bottom. `safeArea` (KitSettings.safeArea, from the shell)
// says how much of each edge they cover; the window hands it to the attached KitSafeArea, which
// every Kit component reads: bars keep their items below KitSafeArea.top while their backgrounds
// reach the window edge, lists keep their last row above KitSafeArea.bottom. Without a shell (desktop
// runs, screenshots without --phone) the insets are 0 at the top and 34 at the bottom; the
// defaults below are for those runs.
// Children are placed in `contentRoot` (an Item filling the window). `overlay` is a second layer
// above it: Sheet, ActionSheet, Alert and ContextMenu move themselves into it while presented,
// so they can be declared inside any Page and still cover the nav bar.
//
// Status bar: `statusBarStyle` is the colour of the shell's status bar content over this app:
// "auto" (dark content in light mode, light in dark mode: right over Kit backgrounds), "light"
// (over dark or photographic tops: camera, viewers, players) or "dark". The window reports the
// resolved style to the shell (KitSettings.reportStatusBarStyle).
import QtQuick
import QtQuick.Window

Window {
    id: win
    width: 393
    height: KitSettings.edgeToEdge ? 851 : 807
    visible: true
    color: KitTheme.background
    default property alias content: contentRootItem.data
    readonly property Item contentRoot: contentRootItem
    readonly property Item overlay: overlayItem
    // Safe-area insets of the window (window units): {top, right, bottom, left}.
    readonly property var safeArea: KitSettings.safeArea
    readonly property real safeTop: KitSettings.safeArea.top
    // Bottom inset of the home indicator; keep tappable content above it.
    readonly property real safeBottom: KitTheme.safeBottom

    KitSafeArea.top: KitSettings.safeArea.top
    KitSafeArea.right: KitSettings.safeArea.right
    KitSafeArea.bottom: KitSettings.safeArea.bottom
    KitSafeArea.left: KitSettings.safeArea.left

    // "auto" | "light" | "dark" (see above).
    property string statusBarStyle: "auto"
    readonly property string effectiveStatusBarStyle: statusBarStyle === "light" || statusBarStyle === "dark"
                                                      ? statusBarStyle : (KitTheme.dark ? "light" : "dark")
    onEffectiveStatusBarStyleChanged: KitSettings.reportStatusBarStyle(effectiveStatusBarStyle)
    Component.onCompleted: KitSettings.reportStatusBarStyle(effectiveStatusBarStyle)

    // Page recession behind a large sheet (0..1, written by Sheet): the content scales to
    // (W - 24) / W from its top edge and moves down 6 pt (plus part of the top inset, so the
    // receded page clears the status bar).
    property real recession: 0

    Item {
        id: contentRootItem
        anchors.fill: parent
        transformOrigin: Item.Top
        scale: 1 - win.recession * 24 / Math.max(1, win.width)
        transform: Translate { y: (6 + win.safeTop / 2) * win.recession }
    }

    Item {
        id: overlayItem
        objectName: "overlayLayer"
        anchors.fill: parent
        z: 10000
    }
}
