import QtQuick
import Tessera.Kit

// A round-ish transport button around one of the app glyphs, springy on press.
//   GlyphButton { glyph: "next"; size: 28; onClicked: Player.next() }
Item {
    id: root
    property string glyph
    property real size: 28
    property color color: KitTheme.label
    property bool highlighted: false          // toggled on: tinted pill behind the glyph
    property color tint: KitTheme.pink
    property bool enabled: true
    readonly property bool pressed: area.pressed
    signal clicked()

    implicitWidth: 56
    implicitHeight: 56
    opacity: enabled ? 1 : 0.35

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(root.width, root.height) - 8
        height: width
        radius: width / 2
        color: root.tint
        opacity: root.highlighted ? (KitTheme.dark ? 0.28 : 0.16) : 0
        Behavior on opacity { NumberAnimation { duration: KitMotion.fast } }
    }
    Glyph {
        anchors.centerIn: parent
        glyph: root.glyph
        size: root.size
        color: root.highlighted ? root.tint : root.color
        scale: root.pressed ? 0.84 : 1
        opacity: root.pressed ? 0.55 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.enabled
        onClicked: root.clicked()
        onDoubleClicked: root.clicked()
    }
}
