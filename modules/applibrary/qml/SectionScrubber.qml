// SectionScrubber — A-Z index on the right edge. Dragging along it selects
// letters (selection haptic only when the resolved letter changes); letters without apps are dimmed and
// resolve to the next available letter via `resolve`.
import QtQuick
import Tessera.Core

Item {
    id: root
    Accessible.role: Accessible.Slider
    Accessible.name: qsTr("Section index")
    Accessible.description: current
    property var letters: []
    // { "A": true ... } letters that have apps.
    property var available: ({})
    // Letter currently under the finger ("" when idle).
    property string current: ""
    readonly property bool scrubbing: area.pressed
    signal letterSelected(string letter)

    // Layout constants.
    readonly property real columnWidth: 28
    readonly property real bubbleSize: 56

    implicitWidth: columnWidth

    function letterAt(y: var): var {
        if (letters.length === 0)
            return ""
        const i = Math.floor(Motion.clamp(y / height, 0, 0.9999) * letters.length)
        return letters[i]
    }
    // The letter itself if it has apps, else the next one that does (the last
    // available one past the end); "" when nothing is available.
    function resolve(letter: var): var {
        const i = letters.indexOf(letter)
        if (i < 0)
            return ""
        for (let j = i; j < letters.length; ++j)
            if (available[letters[j]])
                return letters[j]
        for (let j = letters.length - 1; j >= 0; --j)
            if (available[letters[j]])
                return letters[j]
        return ""
    }
    function _select(y: var): void {
        const l = resolve(letterAt(y))
        if (l === "" || l === current)
            return
        current = l
        Haptics.selection()
        letterSelected(l)
    }

    Column {
        anchors.fill: parent
        Repeater {
            model: root.letters
            delegate: ShellText {
                required property string modelData
                width: root.width
                height: root.height / Math.max(1, root.letters.length)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: modelData
                font: Qt.font({ family: Theme.caption2.family, pixelSize: Theme.caption2.pixelSize, weight: Font.DemiBold })
                color: root.current === modelData && area.pressed ? Theme.accent
                       : root.available[modelData] ? Theme.accent : Theme.tertiaryLabel
            }
        }
    }

    // Bubble with the selected letter, left of the finger.
    Rectangle {
        id: bubble
        objectName: "scrubBubble"
        visible: area.pressed && root.current !== ""
        width: root.bubbleSize
        height: root.bubbleSize
        radius: root.bubbleSize / 2
        x: -width - Theme.spacing.m
        y: Motion.clamp(area.mouseY - height / 2, 0, root.height - height)
        color: Theme.accent
        ShellText {
            anchors.centerIn: parent
            text: root.current
            font: Theme.title1
            color: "#FFFFFF"
        }
    }

    MouseArea {
        id: area
        objectName: "scrubArea"
        anchors.fill: parent
        anchors.leftMargin: -Theme.spacing.m
        preventStealing: true
        onPressed: (m) => root._select(m.y)
        onPositionChanged: (m) => root._select(m.y)
        onReleased: root.current = ""
        onCanceled: root.current = ""
    }
}
