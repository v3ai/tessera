// AndroidButton — capsule button of the Android status card (module private).
import QtQuick
import Tessera.Core

Rectangle {
    id: button
    property alias text: label.text
    property bool primary: true
    // Theme.onAccent reads black for the blue accent in the compiled Theme (core-request
    // "Theme.onAccent is black"); same rule from tokens until that is fixed.
    readonly property color onAccent: Theme.accentName === "yellow" && !Theme.dark ? Theme.label : Theme.veil.onAccent
    signal clicked()

    implicitWidth: Math.max(Theme.minTouchTarget, label.implicitWidth + 2 * Theme.spacing.l)
    implicitHeight: Theme.minTouchTarget
    radius: height / 2
    color: primary ? Theme.accent : Theme.secondaryFill
    opacity: enabled ? 1 : 0.4
    scale: press.value

    ShellText {
        id: label
        anchors.centerIn: parent
        width: Math.min(implicitWidth, button.width - 2 * Theme.spacing.m)
        textStyle: "headline"
        color: button.primary ? button.onAccent : Theme.accent
    }

    SpringValue {
        id: press
        preset: Motion.press
        value: 1
    }

    MouseArea {
        anchors.fill: parent
        onPressed: press.animateTo(0.96)
        onReleased: press.animateTo(1)
        onCanceled: press.animateTo(1)
        onClicked: {
            Haptics.selection()
            button.clicked()
        }
    }
}
