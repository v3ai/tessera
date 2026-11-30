// PowerSheet - what the long press on the power key opens: everything below is
// blurred, a slide-to-power-off track, an emergency track (stub), Restart and
// Cancel. Springs in and out; the scrim swallows touches and closes on a tap.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "powerSheet"

    readonly property bool open: ShellState.powerMenuOpen
    // 0..1, springs.
    readonly property real presence: present.value
    readonly property alias powerSlider: powerSlide
    readonly property alias emergencySlider: emergencySlide

    visible: open || presence > 0.001

    // Local tokens (core has none for these yet; see docs/core-requests/power.md).
    readonly property real buttonHeight: 50
    readonly property real riseDistance: 36

    SpringValue { id: present; preset: Motion.smooth }
    onOpenChanged: {
        if (open) {
            powerSlide.reset()
            emergencySlide.reset()
        }
        if (ShellState.reduceMotion)
            present.snapTo(open ? 1 : 0)
        else
            present.animateTo(open ? 1 : 0)
    }
    Component.onCompleted: present.snapTo(open ? 1 : 0)

    function close() { ShellState.powerMenuOpen = false }

    // Blur everything below, then dim a little.
    Material {
        anchors.fill: parent
        kind: "overlay"
        opacity: Motion.clamp(root.presence, 0, 1)
    }
    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
        opacity: Motion.clamp(root.presence, 0, 1)
    }

    // Scrim: takes the press so nothing underneath reacts; a tap closes.
    MouseArea {
        objectName: "powerScrim"
        anchors.fill: parent
        onClicked: root.close()
    }

    Column {
        id: content
        objectName: "powerContent"
        anchors {
            top: parent.top
            topMargin: Theme.safeArea.top + Theme.spacing.xxxl * 2
            horizontalCenter: parent.horizontalCenter
        }
        width: parent.width - 2 * Theme.margin
        spacing: Theme.spacing.xl
        opacity: Motion.clamp(root.presence, 0, 1)
        transform: Translate { y: -(1 - Motion.clamp(root.presence, 0, 1)) * root.riseDistance }

        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Power")
            font: Theme.headline
            color: Theme.onWallpaperSecondary
        }

        PowerSlider {
            id: powerSlide
            objectName: "powerSlider"
            width: parent.width
            text: qsTr("slide to power off")
            onCommitted: {
                Haptics.notification(Haptics.Success)
                PowerController.powerOff()
            }
        }

        PowerSlider {
            id: emergencySlide
            objectName: "emergencySlider"
            width: parent.width
            text: qsTr("emergency call")
            icon: "call-start-symbolic"
            knobColor: Theme.red
            glyphColor: Theme.onWallpaper
            onCommitted: {
                Haptics.notification(Haptics.Warning)
                PowerController.requestEmergency()
                root.close()
            }
        }

        // Restart
        Rectangle {
            objectName: "rebootButton"
            width: parent.width
            height: root.buttonHeight
            radius: height / 2
            color: Theme.tileOff
            scale: rebootArea.pressed ? 0.97 : 1
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
            ShellText {
                anchors.centerIn: parent
                text: qsTr("Restart")
                font: Theme.headline
                color: Theme.onWallpaper
            }
            MouseArea {
                id: rebootArea
                anchors.fill: parent
                onClicked: {
                    Haptics.impact(Haptics.Medium)
                    PowerController.reboot()
                }
            }
        }
    }

    // Cancel, thumb-reachable at the bottom.
    Rectangle {
        id: cancel
        objectName: "powerCancel"
        anchors {
            bottom: parent.bottom
            bottomMargin: Theme.safeArea.bottom + Theme.spacing.xxxl
            horizontalCenter: parent.horizontalCenter
        }
        width: parent.width - 2 * Theme.margin
        height: root.buttonHeight
        radius: height / 2
        color: Theme.tileOn
        opacity: Motion.clamp(root.presence, 0, 1)
        scale: cancelArea.pressed ? 0.97 : 1
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        ShellText {
            anchors.centerIn: parent
            text: qsTr("Cancel")
            font: Theme.headline
            color: Theme.tileGlyphOn
        }
        MouseArea {
            id: cancelArea
            anchors.fill: parent
            onClicked: {
                Haptics.selection()
                root.close()
            }
        }
    }
}
