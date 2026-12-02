// AccessibilityPage — Reduce Motion (ShellState.reduceMotion) with a spring demo.
import QtQuick
import Tessera.Core

SetupPage {
    id: page
    objectName: "page_accessibility"
    title: qsTr("Motion")
    subtitle: qsTr("Tessera uses lively spring animations. You can tone them down.")
    onPrimaryClicked: assistant.next()

    SetupGroup {
        x: Theme.margin + Theme.spacing.s
        width: page.width - x * 2
        SetupRow {
            objectName: "reduceMotionRow"
            text: qsTr("Reduce Motion")
            interactive: false
            last: true
            SetupSwitch {
                objectName: "reduceMotion"
                accessibleName: qsTr("Reduce Motion")
                checked: ShellState.reduceMotion
                onToggled: (on) => ShellState.reduceMotion = on
            }
        }
    }

    ShellText {
        id: note
        y: 52 + Theme.spacing.m
        x: Theme.margin + Theme.spacing.xl
        width: page.width - x * 2
        text: qsTr("Limits the movement of the interface: pages and windows fade instead of sliding and bouncing.")
        font: Theme.footnote
        color: Theme.secondaryLabel
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }

    // Tap the track: the ball springs across (or just appears, with Reduce Motion).
    Rectangle {
        id: track
        objectName: "motionDemo"
        x: Theme.margin + Theme.spacing.s
        y: note.y + note.height + Theme.spacing.xxxl
        width: page.width - x * 2
        height: 84
        radius: Theme.radius.large
        color: Theme.secondaryBackground

        property bool atEnd: false
        Rectangle {
            id: ball
            width: 52
            height: 52
            radius: 26
            y: 16
            color: Theme.accent
            x: track.atEnd ? track.width - width - 16 : 16
            Behavior on x { SpringBehavior { preset: Motion.bouncy } }
            scale: demoTap.pressed ? 0.9 : 1
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        }
        ShellText {
            anchors.centerIn: parent
            text: qsTr("Tap to try")
            font: Theme.subheadline
            color: Theme.secondaryLabel
        }
        TapHandler {
            id: demoTap
            onTapped: {
                Haptics.impact(Haptics.Light)
                track.atEnd = !track.atEnd
            }
        }
    }
}
