import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Bar button with an app-local glyph (24 x 24 SVG path), until Kit's NavButton takes `iconPath`.
Item {
    id: root
    property string path
    property bool active: false
    property real size: 24
    property real strokeWidth: 2
    property color tint: NotesTheme.barTint
    readonly property bool pressed: area.pressed
    signal clicked()

    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) root.clicked()

    implicitWidth: 44
    implicitHeight: 44
    opacity: !enabled ? 0.4 : (pressed ? 0.45 : 1.0)
    Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }

    Rectangle {
        anchors.centerIn: parent
        width: 36
        height: 32
        radius: 9
        color: NotesTheme.tint
        opacity: root.active ? 0.16 : 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
    }
    KitIcon {
        anchors.centerIn: parent
        path: root.path
        size: root.size
        strokeWidth: root.strokeWidth
        color: root.tint
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
