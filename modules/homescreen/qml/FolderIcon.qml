// FolderIcon - the home screen tile of a folder: a light translucent squircle with a 3x3 preview
// of the first nine apps of its first folder page (13 pt mini icons, 3.5 pt apart, 7 pt inset
// on a 60 pt tile; scaled with `size`).
import QtQuick
import Tessera.Core

Item {
    id: root
    property var apps: []
    property real size: 60
    property bool highlighted: false
    property bool live: true
    readonly property real unit: size / 60
    readonly property real mini: 13 * unit
    readonly property real gap: 3.5 * unit
    readonly property real pad: (size - 3 * mini - 2 * gap) / 2

    implicitWidth: size
    implicitHeight: size

    Material {
        anchors.fill: parent
        kind: "thin"
        live: root.live
        source: Backdrops.wallpaper
        radius: Theme.radius.icon(root.size)
    }
    Rectangle {   // soft rim, like the glass edge of the tile
        anchors.fill: parent
        radius: Theme.radius.icon(root.size)
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, root.highlighted ? 0.55 : 0.18)
    }
    Grid {
        objectName: "folderMiniGrid"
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
