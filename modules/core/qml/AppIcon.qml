// AppIcon — an application icon on the shell's continuous-corner tile.
//   AppIcon { appId: model.appId; size: Theme.iconSize.app }
// or pass `source` directly (AppModel's iconSource role).
import QtQuick

Item {
    id: root
    property string appId
    property string source: appId.length > 0 ? (AppModel.app(appId).iconSource || "") : ""
    property real size: Theme.iconSize.app
    // Darken while pressed (homescreen/dock/app library press feedback).
    property bool pressed: false

    implicitWidth: size
    implicitHeight: size

    Image {
        id: image
        anchors.fill: parent
        source: root.source
        sourceSize: Qt.size(Math.ceil(root.size * Screen.devicePixelRatio), Math.ceil(root.size * Screen.devicePixelRatio))
        smooth: true
        mipmap: true
        opacity: root.pressed ? 0.55 : 1.0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }
}
