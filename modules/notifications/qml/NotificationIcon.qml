// NotificationIcon - the app tile shown on the left of every notification.
// An installed app shows its own icon. For an unknown sender (notify-send, a
// script) the icon name or picture file is drawn on a rounded tile in full
// colour; symbolic names get a white glyph on a neutral tile, and anything
// that does not resolve falls back to a letter tile.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string appId
    property string iconName
    property string appName
    property real size: NotificationActions.tileSize

    readonly property string appIconSource: appId.length > 0 ? (AppModel.app(appId).iconSource || "") : ""
    readonly property bool symbolic: iconName.indexOf("-symbolic") > 0
    // Full-colour icon (theme name or picture file): the shell's tile renderer clips and falls back.
    readonly property string colourSource: iconName.length > 0 && !symbolic
        ? "image://tessera/appicon/" + encodeURIComponent(appName.length > 0 ? appName : iconName)
          + "?icon=" + encodeURIComponent(iconName) + "&name=" + encodeURIComponent(appName)
        : ""
    readonly property bool colourReady: colourSource.length > 0 && colourImage.status === Image.Ready

    implicitWidth: size
    implicitHeight: size

    AppIcon {
        anchors.fill: parent
        visible: root.appIconSource.length > 0
        appId: root.appId
        size: root.size
    }

    Image {
        id: colourImage
        objectName: "colourIcon"
        anchors.fill: parent
        visible: root.appIconSource.length === 0 && root.colourReady
        source: root.appIconSource.length === 0 ? root.colourSource : ""
        sourceSize: Qt.size(Math.ceil(root.size * Screen.devicePixelRatio), Math.ceil(root.size * Screen.devicePixelRatio))
        smooth: true
        asynchronous: false
    }

    Rectangle {
        anchors.fill: parent
        visible: root.appIconSource.length === 0 && !root.colourReady
        radius: Theme.radius.icon(root.size)
        color: Theme.blue

        Icon {
            anchors.centerIn: parent
            visible: root.symbolic
            name: root.iconName
            color: NotificationActions.onAccent
            size: root.size * 0.58
        }
        ShellText {
            anchors.centerIn: parent
            visible: !root.symbolic
            text: root.appName.length > 0 ? root.appName.charAt(0).toUpperCase() : ""
            font: Theme.headline
            color: NotificationActions.onAccent
        }
    }
}
