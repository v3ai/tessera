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
    readonly property real _stagger: ShellState.reduceMotion ? 0 : 38
    readonly property real _lift: ShellState.reduceMotion ? 0 : 26

    implicitWidth: row.implicitWidth * row.scale
    implicitHeight: fontSize * 1.3
    height: implicitHeight
    width: implicitWidth

    function _exitTime() { return Math.max(220, Array.from(currentText).length * _stagger + 380) }

    Row {
        id: row
        anchors.centerIn: parent
        scale: row.implicitWidth > root.maxWidth ? root.maxWidth / row.implicitWidth : 1
        Repeater {
            model: Array.from(root.currentText)
            delegate: Text {
                id: glyph
                required property string modelData
                required property int index
                property bool up: false
                text: modelData
                textFormat: Text.PlainText
                font.family: Theme.displayFontFamily
                font.pixelSize: root.fontSize
                font.weight: Font.Bold
                font.letterSpacing: -0.5
                color: root.currentTint
                opacity: up ? 1 : 0
                y: up ? 0 : (root._entering ? root._lift : -root._lift)
                Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
                Behavior on y { SpringBehavior { preset: Motion.bouncy } }
                Timer {
                    id: delay
                    interval: Math.round(glyph.index * root._stagger)
                    onTriggered: glyph.up = root._shown
                }
                Connections {
                    target: root
                    function on_ShownChanged() { delay.restart() }
                }
                Component.onCompleted: delay.restart()
            }
        }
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
