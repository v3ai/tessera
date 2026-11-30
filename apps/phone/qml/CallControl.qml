import QtQuick
import Tessera.Kit

// A round button with a caption on the call screen (Mute, Keypad, Speaker, Hold). `active` turns
// it solid, like a toggled switch.
Item {
    id: ctl
    property string glyph                    // SVG path (24 grid)
    property string iconName
    property string text
    property bool active: false
    property real size: 76
    property real glyphStrokeWidth: 2
    readonly property color ink: "#FFFFFF"
    signal clicked()

    width: size
    height: size + 26
    opacity: enabled ? 1 : 0.4

    Rectangle {
        id: disc
        width: ctl.size
        height: ctl.size
        radius: width / 2
        color: ctl.active ? ctl.ink : Qt.rgba(1, 1, 1, 0.18)
        scale: area.pressed ? 0.94 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Behavior on color { ColorAnimation { duration: KitMotion.fast } }
        KitIcon {
            anchors.centerIn: parent
            name: ctl.iconName !== "" ? ctl.iconName : "info"
            path: ctl.glyph
            size: 30
            strokeWidth: ctl.glyphStrokeWidth
            color: ctl.active ? Qt.darker(KitTheme.indigo, 2.6) : ctl.ink
        }
    }
    KitText {
        anchors.horizontalCenter: parent.horizontalCenter
        y: ctl.size + 6
        text: ctl.text
        font: KitTheme.caption1
        color: ctl.ink
    }
    MouseArea {
        id: area
        anchors.fill: disc
        enabled: ctl.enabled
        onClicked: { KitHaptics.selection(); ctl.clicked() }
        onDoubleClicked: { KitHaptics.selection(); ctl.clicked() }
    }
}
