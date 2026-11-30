import QtQuick
import Tessera.Kit

// Translucent bar at the bottom of a page; children go into the 49 pt strip above the
// home indicator inset.
Item {
    id: bar
    default property alias content: inner.data
    readonly property real stripHeight: KitTheme.tabBarHeight
    width: parent ? parent.width : 393
    height: stripHeight + KitTheme.safeBottom
    anchors.bottom: parent ? parent.bottom : undefined

    Rectangle {
        anchors.fill: parent
        color: KitTheme.chromeFill
    }
    Rectangle {
        width: parent.width
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    Item {
        id: inner
        width: parent.width
        height: bar.stripHeight
    }
}
