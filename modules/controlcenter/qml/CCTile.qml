// CCTile — a pressable Control Center button: rounded square (or circle) with a glyph.
// Press scales it down with a spring; a tap gives a selection haptic.
import QtQuick
import Tessera.Core

Item {
    id: root

    property string icon
    property bool active: false
    property bool circle: false
    property color activeColor: Theme.tileOn
    property color activeGlyph: Theme.tileGlyphOn
    property color inactiveColor: Theme.tileOff
    property color inactiveGlyph: Theme.tileGlyphOff
    property real glyphSize: Theme.iconSize.tileGlyph
    property real cornerRadius: Theme.radius.tile
    property bool dimmed: false
    readonly property bool pressed: tap.pressed
    // Pressed tiles shrink a little; modules may grow instead (see pressedScale).
    property real pressedScale: 0.92

    signal clicked()
    signal longPressed()

    // Opening reveal (ControlCenter row stagger) multiplies in.
    property real reveal: 1
    opacity: (dimmed ? 0.4 : 1) * reveal
    scale: tap.pressed ? pressedScale : 1
    Behavior on scale { SpringBehavior { preset: Motion.snappy } }

    Rectangle {
        anchors.fill: parent
        radius: root.circle ? Math.min(width, height) / 2 : root.cornerRadius
        color: root.active ? root.activeColor : root.inactiveColor
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }

    CCGlyph {
        anchors.centerIn: parent
        name: root.icon
        size: root.glyphSize
        color: root.active ? root.activeGlyph : root.inactiveGlyph
    }

    TapHandler {
        id: tap
        enabled: !root.dimmed
        longPressThreshold: 0.45
        onTapped: {
            Haptics.selection()
            root.clicked()
        }
        onLongPressed: {
            Haptics.impact(Haptics.Medium)
            root.longPressed()
        }
    }
}
