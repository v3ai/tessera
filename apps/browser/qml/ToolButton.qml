// ToolButton - one slot of the address bar's toolbar: a Kit line icon (or raw path), 44 pt target.
import QtQuick
import Tessera.Kit

Item {
    id: root
    property string iconName
    property string path
    property bool onDark: false             // white glyphs on the dark private chrome
    property string accessibleName
    property bool active: false             // tinted with the accent (e.g. bookmarked)
    property color tint: KitTheme.accent
    property alias content: extra.data      // custom glyph instead of the icon (tabs counter)
    signal clicked()
    signal pressAndHold()

    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled) root.clicked()

    implicitWidth: 56
    implicitHeight: 44
    opacity: !enabled ? 0.3 : (area.pressed ? 0.5 : 1)
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    KitIcon {
        anchors.centerIn: parent
        visible: root.iconName !== "" || root.path !== ""
        name: root.iconName
        path: root.path
        size: 24
        strokeWidth: 1.9
        color: root.active ? root.tint : (root.onDark ? "#FFFFFF" : KitTheme.accent)
    }
    Item {
        id: extra
        anchors.fill: parent
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: { KitHaptics.selection(); root.clicked() }
        onPressAndHold: root.pressAndHold()
    }
}
