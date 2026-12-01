import QtQuick
import Tessera.Kit

// Section index on the right edge (spec 4.2): a 16 pt column overlaying the rows, A-Z and #, all in
// the accent colour, spread over `availableHeight` (minus 8 pt at each end) with the pitch capped
// at 14 pt. Touch or drag: jump to the section under the finger (or the next one that has rows),
// selection haptic per change, a letter bubble beside the column while dragging.
//   Scrubber { sections: ContactStore.sections; availableHeight: ...; onScrubbed: (letter) => ... }
Item {
    id: root
    objectName: "scrubber"
    property var sections: []               // letters that have rows
    property real availableHeight: 600
    readonly property var letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZ#".split("")
    readonly property real cellHeight: Math.min(ContactsTokens.indexMaxPitch, (availableHeight - 16) / letters.length)
    property string current: ""
    readonly property bool active: area.pressed
    signal scrubbed(string letter)

    width: ContactsTokens.indexWidth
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
            delegate: KitText {
                required property string modelData
                objectName: "indexLetter"
                width: root.width
                height: root.cellHeight
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                elide: Text.ElideNone
                font.family: KitTheme.caption2.family
                font.pixelSize: KitTheme.caption2.pixelSize
                font.weight: Font.DemiBold
                color: KitTheme.accent            // every letter the same colour (4.2)
            }
        }
    }

    // Letter bubble beside the finger: 56 pt rounded square.
    Rectangle {
        objectName: "scrubberBubble"
        visible: root._show > 0.01
        opacity: root._show
        scale: 0.6 + 0.4 * root._show
        width: 56
        height: 56
        radius: KitTheme.radius.medium + 2
        x: -width - KitTheme.spacing.l
        y: root.bubbleY - height / 2
        color: KitTheme.chromeFill
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        KitText {
            anchors.centerIn: parent
            text: root.current
            font: KitTheme.title1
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
