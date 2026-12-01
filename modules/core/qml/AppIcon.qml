// AppIcon — an application icon on the shell's continuous-corner tile.
//   AppIcon { appId: model.appId; size: Theme.iconSize.app }
// or pass `source` directly (AppModel's iconSource role).
import QtQuick

Item {
    id: root
    property string appId
    property string source: appId.length > 0 ? (AppModel.app(appId).iconSource || "") : ""
    property real size: Theme.iconSize.app
    // Darken while pressed (homescreen/dock/app library press feedback): a black veil masked to the
    // tile (Theme.dim.iconPressed), on at once on press, faded out over Motion.fast on release.
    // The icon stays opaque, so the wallpaper never shows through it.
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
    }

    ContinuousRect {
        id: shade
        objectName: "appIconPressedShade"
        anchors.fill: parent
        superellipse: true
        color: Theme.dim.iconPressed
        opacity: 0
        visible: opacity > 0
    }

    states: State {
        name: "down"
        when: root.pressed
        PropertyChanges { shade.opacity: 1 }
    }
    transitions: Transition {
        from: "down"
        to: ""
        NumberAnimation { target: shade; property: "opacity"; duration: Motion.fast }
    }
}
