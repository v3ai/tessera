// GreetingWord — our own greeting animation. Each glyph of the current word rises
// into place with a stagger and a spring, rests, then lifts away; then the next
// word (another language, another tint) takes over. Original work.
import QtQuick
import Tessera.Core

Item {
    id: root

    // [{text, tint}]
    property var words: []
    property bool running: true
    property int hold: 1900
    readonly property int index: _index
    readonly property string currentText: words.length > 0 ? words[_index % words.length].text : ""
    readonly property color currentTint: words.length > 0 ? words[_index % words.length].tint : Theme.accent
    property int fontSize: 58
    property real maxWidth: 320

    property int _index: 0
    property bool _shown: false
    property bool _entering: true
    readonly property real _lift: ShellState.reduceMotion ? 0 : 26

    implicitWidth: label.implicitWidth * label.scale
    implicitHeight: fontSize * 1.3
    height: implicitHeight
    width: implicitWidth

    function _exitTime(): var { return ShellState.reduceMotion ? 120 : 380 }

    // One Text per word: shaping, kerning and right-to-left scripts stay intact.
    // The word rises, blurs in through opacity and a slight scale, lifts away on exit.
    Text {
        id: label
        anchors.centerIn: parent
        readonly property real fit: implicitWidth > root.maxWidth ? root.maxWidth / implicitWidth : 1
        readonly property bool up: root._shown
        text: root.currentText
        textFormat: Text.PlainText
        font.family: Theme.displayFontFamily
        font.pixelSize: root.fontSize
        font.weight: Font.Bold
        color: root.currentTint
        opacity: up ? 1 : 0
        scale: fit * (up ? 1 : 0.94)
        property real lift: up ? 0 : (root._entering ? root._lift : -root._lift)
        transform: Translate { y: label.lift }
        Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
        Behavior on scale { SpringBehavior { preset: Motion.bouncy } }
        Behavior on lift { SpringBehavior { preset: Motion.bouncy } }
    }

    // Colour crossfade for anything that follows the tint (glow behind the word).
    Timer {
        id: holdTimer
        interval: root.hold
        running: root.running && root.words.length > 1 && root._shown
        onTriggered: {
            root._entering = false
            root._shown = false
            swap.interval = root._exitTime()
            swap.restart()
        }
    }
    Timer {
        id: swap
        onTriggered: {
            root._entering = true
            root._index = (root._index + 1) % root.words.length
            root._shown = true
        }
    }
    Component.onCompleted: _shown = true
}
