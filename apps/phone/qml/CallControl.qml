import QtQuick
import Tessera.Kit

// A round call-screen button with a lower-case caption (spec 3.7): speaker, mute, keypad, hold,
// message. `active` (speaker on, muted, held) turns it white with a dark glyph.
Item {
    id: ctl
    property string glyph                    // SVG path (24 grid)
    property string text
    property bool active: false
    property real size: PhoneTokens.callButton
    property real glyphStrokeWidth: 2
    readonly property bool pressed: area.pressed
    signal clicked()

    width: size
    height: size
    opacity: enabled ? 1 : 0.35
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checkable: true
    Accessible.checked: active

    Rectangle {
        id: disc
        width: ctl.size
        height: ctl.size
        radius: width / 2
        color: ctl.active ? (ctl.pressed ? PhoneTokens.callButtonSelectedPressed : PhoneTokens.callButtonSelected)
                          : (ctl.pressed ? PhoneTokens.callButtonPressed : PhoneTokens.callButtonFill)
        scale: ctl.pressed ? 0.92 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        KitIcon {
            anchors.centerIn: parent
            path: ctl.glyph
            size: 30
            strokeWidth: ctl.glyphStrokeWidth
            color: ctl.active ? PhoneTokens.callGlyphSelected : PhoneTokens.callInk
        }
    }
    KitText {
        objectName: "caption"
        anchors.horizontalCenter: parent.horizontalCenter
        y: ctl.size + 8
        text: ctl.text
        font: KitTheme.footnote
        color: PhoneTokens.callInk
        elide: Text.ElideNone
    }
    MouseArea {
        id: area
        anchors.fill: disc
        enabled: ctl.enabled
        onClicked: { KitHaptics.selection(); ctl.clicked() }
        onDoubleClicked: { KitHaptics.selection(); ctl.clicked() }
    }
}
