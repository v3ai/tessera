// NotificationIcon - the app tile shown on the left of every notification.
// An installed app shows its own icon; an unknown sender (notify-send, a
// script) gets its icon name on a neutral rounded tile, or a letter tile.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string appId
    property string iconName
    property string appName
    property real size: 38

    readonly property string appIconSource: appId.length > 0 ? (AppModel.app(appId).iconSource || "") : ""

    implicitWidth: size
    implicitHeight: size

    AppIcon {
        anchors.fill: parent
        visible: root.appIconSource.length > 0
        appId: root.appId
        size: root.size
    }

    Rectangle {
        anchors.fill: parent
        visible: root.appIconSource.length === 0
        radius: Theme.radius.icon(root.size)
        color: Theme.blue

        Icon {
            anchors.centerIn: parent
            visible: root.iconName.length > 0
            name: root.iconName
            color: "#FFFFFF"
            size: root.size * 0.58
        }
        ShellText {
            anchors.centerIn: parent
            visible: root.iconName.length === 0
            text: root.appName.length > 0 ? root.appName.charAt(0).toUpperCase() : ""
            font: Theme.headline
            color: "#FFFFFF"
        }
    }
}
