// SearchPill - the small "Search" capsule above the dock; a tap opens search.
import QtQuick
import Tessera.Core

Item {
    id: root
    property bool pressed: false
    implicitWidth: 96
    implicitHeight: 30

    Material {
        anchors.fill: parent
        kind: "dock"
        source: Backdrops.wallpaper
        radius: height / 2
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.3)
        opacity: root.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
    }
    Row {
        anchors.centerIn: parent
        spacing: 5
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "system-search-symbolic"; size: 13; color: Theme.onWallpaper }
        ShellText { text: qsTr("Search"); font: Theme.footnote; color: Theme.onWallpaper }
    }
}
