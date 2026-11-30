// SectionScrubber — A-Z index on the right edge. Dragging along it selects
// letters (selection haptic per change); letters without apps are dimmed and
// resolve to the next available letter via `resolve`.
import QtQuick
import Tessera.Core

Item {
    id: root
    property var letters: []
    // { "A": true ... } letters that have apps.
    property var available: ({})
    // Letter currently under the finger ("" when idle).
    property string current: ""
    readonly property bool scrubbing: area.pressed
    signal letterSelected(string letter)

    implicitWidth: 28

    function letterAt(y) {
        if (letters.length === 0)
            return ""
        const i = Math.floor(Motion.clamp(y / height, 0, 0.9999) * letters.length)
        return letters[i]
    }
    function _select(y) {
        const l = letterAt(y)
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
        width: 56
        height: 56
        radius: 28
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
