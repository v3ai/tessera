import QtQuick
import Tessera.Kit
import "PhoneFormat.js" as Fmt

// One round keypad key: digit, letters below. Reports the press at once (so the tone and the
// haptic tick are immediate) and a long press for keys that have an alternate (0 -> +).
Item {
    id: key
    property string digit
    property string alt: ""                    // shown instead of the letters, e.g. "+" under 0
    property real size: 78
    property color fill: KitTheme.fill
    property color pressFill: KitTheme.secondaryFill
    property color ink: KitTheme.label
    property color letterInk: KitTheme.label
    readonly property bool pressed: area.pressed
    signal pressedDown()
    signal longPressed()

    width: size
    height: size
    objectName: "key_" + digit

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: key.fill
    }
    // Press feedback: lights up instantly, fades out after the release.
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: key.pressFill
        opacity: area.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: area.pressed ? 0 : KitMotion.slow } }
    }
    Column {
        anchors.centerIn: parent
        spacing: -2
        KitText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: key.digit
            color: key.ink
            font.family: KitTheme.displayFontFamily
            font.pixelSize: key.size * 0.42
            font.weight: Font.Light
            // The star glyph sits high in most fonts.
            topPadding: key.digit === "*" ? key.size * 0.08 : 0
        }
        KitText {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: text !== ""
            text: key.alt !== "" ? key.alt : Fmt.letters[key.digit] || ""
            color: key.letterInk
            font.family: KitTheme.fontFamily
            font.pixelSize: key.size * 0.135
            font.weight: Font.Bold
            font.letterSpacing: 1.6
            height: key.size * 0.16
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        pressAndHoldInterval: 450
        onPressed: { KitHaptics.selection(); key.pressedDown() }
        onPressAndHold: key.longPressed()
    }
}
