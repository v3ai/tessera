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
    // After the hold the finger moved: drag the app out (scene coordinates).
    signal dragStarted(string appId, point scenePoint)
    signal dragMoved(point scenePoint)
    signal dragEnded()

    readonly property Item iconItem: icon
    readonly property bool pressed: tap.pressed
    implicitWidth: size
    // Badge count for the accessible description (shared Badges store).
    readonly property int badgeCount: Badges.counts[appId] || 0

    Accessible.role: Accessible.Button
    Accessible.name: AppModel.app(root.appId).name || root.appId
    Accessible.description: badgeCount === 1 ? qsTr("1 notification")
                          : badgeCount > 1 ? qsTr("%1 notifications").arg(badgeCount) : ""
    Accessible.focusable: true
    Accessible.onPressAction: root.activated(root.appId, icon)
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
    HoldArea {
        id: tap
        objectName: "appTileArea"
        anchors.fill: parent
        onTapped: root.activated(root.appId, icon)
        onHeld: root.held(root.appId, icon)
        onDragStarted: (p) => root.dragStarted(root.appId, p)
        onDragMoved: (p) => root.dragMoved(p)
        onDragEnded: root.dragEnded()
    }
}
