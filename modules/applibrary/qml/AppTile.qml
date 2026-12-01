// AppTile — an app icon that activates on tap (library icons: cards, folders).
import QtQuick
import Tessera.Core

Item {
    id: root
    property string appId
    property real size: Theme.iconSize.appLibrary
    // Show the app name below the icon.
    property bool showLabel: false
    signal activated(string appId, Item iconItem)
    // Touch-and-hold for 0.5 s (the library shows its menu).
    signal held(string appId, Item iconItem)

    readonly property Item iconItem: icon
    readonly property bool pressed: tap.pressed
    implicitWidth: size
    implicitHeight: size + (showLabel ? 22 : 0)

    AppIcon {
        id: icon
        objectName: "appIcon"
        appId: root.appId
        size: root.size
        pressed: tap.pressed
        anchors.horizontalCenter: parent.horizontalCenter
    }
    ShellText {
        visible: root.showLabel
        anchors.top: icon.bottom
        anchors.topMargin: 5
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: AppModel.app(root.appId).name || ""
        font: Theme.iconLabel
        color: Theme.onWallpaper
    }
    TapHandler {
        id: tap
        longPressThreshold: 0.5
        onTapped: root.activated(root.appId, icon)
        onLongPressed: root.held(root.appId, icon)
    }
}
