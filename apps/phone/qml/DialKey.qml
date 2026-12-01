import QtQuick
import Tessera.Kit
import "PhoneFormat.js" as Fmt
import "PhoneGlyphs.js" as Glyphs

// One round keypad key (spec 3.2): digit, letters below ("+" under 0, a voicemail glyph under 1
// when a voicemail number is set). Lights up on touch-down with no animation and fades back over
// 400 ms after the release; reports the press at once (the digit is typed, the tone and the haptic
// tick happen on touch-down). Every key tracks its own touch point, so two fingers on two keys type
// two digits; sliding off a key keeps it lit and types nothing more.
Item {
    id: key
    property string digit
    property real size: PhoneTokens.keySize
    property color fill: PhoneTokens.keyFill
    property color pressFill: PhoneTokens.keyPressed
    property color ink: KitTheme.label
    property bool showVoicemail: false
    property int longPressMs: 0                 // 0: no long press
    readonly property bool pressed: point.active
    signal pressedDown()
    signal longPressed()

    width: size
    height: size
    objectName: "key_" + digit
    Accessible.role: Accessible.Button
    Accessible.name: digit + (Fmt.letters[digit] ? ", " + Fmt.letters[digit].split("").join(" ") : "")

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: key.fill
    }
    Rectangle {
        objectName: "keyHighlight"
        anchors.fill: parent
        radius: width / 2
        color: key.pressFill
        opacity: key.pressed ? 1 : 0
        // A colour fade (not motion): instant on, slow off.
        Behavior on opacity {
            NumberAnimation {
                duration: key.pressed ? 0 : PhoneTokens.keyFadeMs
                easing.type: Easing.OutQuad
            }
        }
    }

    readonly property string sub: digit === "0" ? "+" : (Fmt.letters[digit] || "")
    KitText {
        id: digitText
        anchors.horizontalCenter: parent.horizontalCenter
        // Centred 4 pt above the key centre when a second line follows, centred otherwise.
        y: (key.height - height) / 2 - (key.sub !== "" || key.showVoicemail ? key.size * 0.10 : 0)
           + (key.digit === "*" ? key.size * 0.07 : 0)
        text: key.digit
        color: key.ink
        font: PhoneTokens.digitFont
        elide: Text.ElideNone
    }
    KitText {
        objectName: "keyLetters"
        anchors.horizontalCenter: parent.horizontalCenter
        visible: key.sub !== ""
        y: digitText.y + digitText.baselineOffset + 14 - baselineOffset
        text: key.sub
        color: key.ink
        font: key.digit === "0" ? PhoneTokens.plusFont : PhoneTokens.lettersFont
        elide: Text.ElideNone
    }
    KitIcon {
        objectName: "keyVoicemail"
        anchors.horizontalCenter: parent.horizontalCenter
        visible: key.showVoicemail
        y: digitText.y + digitText.baselineOffset + 4
        path: Glyphs.voicemail
        size: 12
        strokeWidth: 2.4
        color: key.ink
    }

    PointHandler {
        id: point
        onActiveChanged: {
            if (active) {
                key.pressedDown()
                if (key.longPressMs > 0)
                    hold.restart()
            } else {
                hold.stop()
            }
        }
    }
    Timer {
        id: hold
        interval: Math.max(1, key.longPressMs)
        onTriggered: if (key.pressed) key.longPressed()
    }
}
