// SearchPill - the search face of the PageControl: magnifier + "Search". The capsule behind it
// belongs to PageControl; a tap (handled by the home screen) opens search.
import QtQuick
import Tessera.Core

Item {
    id: root
    implicitWidth: row.implicitWidth
    implicitHeight: 30
    width: implicitWidth
    height: implicitHeight

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "system-search-symbolic"; size: 13; color: Theme.onWallpaper }
        ShellText { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Search"); font: Theme.footnote; color: Theme.onWallpaper }
    }
}
