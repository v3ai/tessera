// Tessera.Power / PowerLayer: power key, auto-lock, blanking, proximity and the
// incoming-call card. Logic lives in PowerController (C++); this is its view.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    readonly property bool blanked: !ShellState.screenOn
    readonly property bool ringing: PowerController.incomingCall

    Component.onCompleted: PowerController.start()

    Connections {
        target: HardwareKeys
        function onPowerLongPress() {
            if (!ShellState.screenOn)
                return
            Haptics.impact(Haptics.Heavy)
            ShellState.powerMenuOpen = true
        }
    }

    // Power sheet.
    Item {
        anchors.fill: parent
        visible: ShellState.powerMenuOpen
        Rectangle { anchors.fill: parent; color: Theme.dimmer }
        TapHandler { onTapped: ShellState.powerMenuOpen = false }
        Placeholder {
            objectName: "powerSheet"
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.margin
            height: 140
            title: "Slide to power off"
            note: "TODO(power): slider, emergency call, cancel; low-battery alerts"
        }
    }

    // Incoming call: sits above the lock screen (slot z 90) and stays usable
    // while the phone is locked.
    Item {
        id: call
        objectName: "incomingCall"
        anchors.fill: parent
        visible: root.ringing && !root.blanked
        Rectangle { anchors.fill: parent; color: Theme.dimmer }
        MouseArea { anchors.fill: parent }

        Rectangle {
            id: card
            anchors {
                top: parent.top
                topMargin: Theme.statusBarHeight + Theme.spacing.m
                horizontalCenter: parent.horizontalCenter
            }
            width: parent.width - 2 * Theme.margin
            height: column.implicitHeight + 2 * Theme.spacing.l
            radius: Theme.radius.large
            color: Theme.secondaryBackground

            Column {
                id: column
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.spacing.l }
                spacing: Theme.spacing.m
                ShellText {
                    objectName: "callTitle"
                    width: parent.width
                    text: "Incoming call"
                    font: Theme.title2
                    color: Theme.label
                    horizontalAlignment: Text.AlignHCenter
                }
                ShellText {
                    width: parent.width
                    text: Telephony.operatorName
                    font: Theme.subheadline
                    color: Theme.secondaryLabel
                    horizontalAlignment: Text.AlignHCenter
                }
                Row {
                    spacing: Theme.spacing.m
                    Repeater {
                        model: [
                            { name: "declineCall", label: "Decline", accept: false },
                            { name: "acceptCall", label: "Accept", accept: true }
                        ]
                        delegate: Rectangle {
                            id: btn
                            required property var modelData
                            objectName: modelData.name
                            width: (column.width - Theme.spacing.m) / 2
                            height: 50
                            radius: height / 2
                            color: modelData.accept ? Theme.green : Theme.red
                            ShellText {
                                anchors.centerIn: parent
                                text: btn.modelData.label
                                font: Theme.headline
                                color: Theme.onWallpaper
                            }
                            TapHandler {
                                onTapped: {
                                    Haptics.impact(Haptics.Medium)
                                    if (btn.modelData.accept)
                                        Telephony.accept()
                                    else
                                        Telephony.hangup()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Blanked display: solid black that swallows input. Real DPMS (when the
    // device offers it) is switched by PowerController; this covers the rest.
    Rectangle {
        objectName: "blankCover"
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 1)
        visible: root.blanked
        MouseArea { anchors.fill: parent }
    }
}
