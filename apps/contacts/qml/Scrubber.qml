import QtQuick
import Tessera.Kit

// Alphabet index on the right edge: drag along it to jump between sections.
//   Scrubber { sections: ContactStore.sections; onScrubbed: (letter) => ... }
Item {
    id: root
    objectName: "scrubber"
    property var sections: []               // letters that have rows
    readonly property var letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZ#".split("")
    property real cellHeight: 15
    property string current: ""
    readonly property bool active: area.pressed
    signal scrubbed(string letter)

    width: 20
    height: letters.length * cellHeight

    function _target(i) {
        // The first letter at or after i that has rows; the last one when none follows.
        for (let k = i; k < letters.length; ++k)
            if (sections.indexOf(letters[k]) >= 0)
                return letters[k]
        return sections.length > 0 ? sections[sections.length - 1] : ""
    }
    function scrubTo(y) {
        const i = Math.max(0, Math.min(letters.length - 1, Math.floor(y / cellHeight)))
        const t = _target(i)
        bubbleY = Math.max(0, Math.min(height, y))
        if (t === "" || t === current)
            return
        current = t
        KitHaptics.selection()
        scrubbed(t)
    }

    property real bubbleY: 0
    property real _show: area.pressed ? 1 : 0
    Behavior on _show { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        Repeater {
            model: root.letters
            delegate: Item {
                required property string modelData
                width: root.width
                height: root.cellHeight
                KitText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: modelData
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideNone
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.caption2.pixelSize
                    font.weight: Font.DemiBold
                    color: root.sections.indexOf(modelData) >= 0 ? KitTheme.accent : KitTheme.tertiaryLabel
                }
            }
        }
    }

    // Letter bubble beside the finger.
    Rectangle {
        objectName: "scrubberBubble"
        visible: root._show > 0.01
        opacity: root._show
        scale: 0.6 + 0.4 * root._show
        width: 56
        height: 56
        radius: 28
        x: -width - KitTheme.spacing.l
        y: root.bubbleY - height / 2
        color: KitTheme.accent
        KitText {
            anchors.centerIn: parent
            text: root.current
            color: "#FFFFFF"
            font.family: KitTheme.displayFontFamily
            font.pixelSize: 28
            font.weight: Font.DemiBold
            elide: Text.ElideNone
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.leftMargin: -KitTheme.spacing.s
        preventStealing: true
        onPressed: (m) => root.scrubTo(m.y)
        onPositionChanged: (m) => root.scrubTo(m.y)
        onReleased: root.current = ""
        onCanceled: root.current = ""
    }
}
