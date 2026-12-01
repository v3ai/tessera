import QtQuick
import Tessera.Kit

// The pulse a search result leaves on its target row: the pressed fill fades in and out twice.
// Created on the row by RootPage.highlight(); destroys itself when done. `pulses` counts finished
// pulses (tests read it through the objectName "highlightPulse").
Rectangle {
    id: pulse
    objectName: "highlightPulse"
    property int pulses: 0
    anchors.fill: parent
    z: 100
    color: KitTheme.pressedFill
    opacity: 0
    topLeftRadius: parent && parent.isFirst ? parent.cornerRadius : 0
    topRightRadius: parent && parent.isFirst ? parent.cornerRadius : 0
    bottomLeftRadius: parent && parent.isLast ? parent.cornerRadius : 0
    bottomRightRadius: parent && parent.isLast ? parent.cornerRadius : 0

    SequentialAnimation {
        running: true
        loops: 2
        // About 1.2 s for both pulses. A fade, not movement: Reduce Motion shortens it like every Kit duration.
        NumberAnimation { target: pulse; property: "opacity"; to: 1; duration: KitMotion.normal; easing.type: Easing.OutQuad }
        NumberAnimation { target: pulse; property: "opacity"; to: 0; duration: KitMotion.slow; easing.type: Easing.InQuad }
        ScriptAction { script: pulse.pulses += 1 }
        onFinished: pulse.done = true
    }
    property bool done: false
    onDoneChanged: if (done) pulse.opacity = 0
}
