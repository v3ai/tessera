// FolderIcon - the home screen tile of a folder: a frosted squircle with a 3x3 preview of its apps.
import QtQuick
import Tessera.Core

Item {
    id: root
    property var apps: []
    property real size: Theme.iconSize.app
    property bool highlighted: false
    property bool live: true
    readonly property real pad: size * 0.1
    readonly property real mini: (size - 2 * pad - 2 * gap) / 3
    readonly property real gap: size * 0.045

    implicitWidth: size
    implicitHeight: size

    Material {
        anchors.fill: parent
        kind: "ultraThin"
        live: root.live
        source: Backdrops.wallpaper
        radius: Theme.radius.icon(root.size)
    }
    Rectangle {   // a little light so the glass reads on dark wallpapers
        anchors.fill: parent
        radius: Theme.radius.icon(root.size)
        color: Qt.rgba(1, 1, 1, 0.14)
    }
    Rectangle {   // soft rim, like the glass edge of the tile
        anchors.fill: parent
        radius: Theme.radius.icon(root.size)
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, root.highlighted ? 0.55 : 0.18)
    }
    Grid {
        x: root.pad
        y: root.pad
        columns: 3
        spacing: root.gap
        Repeater {
            model: Math.min(9, root.apps.length)
            AppIcon {
                required property int index
                appId: root.apps[index]
                size: root.mini
            }
        }
    }
}
