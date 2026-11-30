// LowBatteryAlert - centered alert shown when the battery falls through 20 % and
// 10 % while discharging. Offers Low Power Mode (when it is not on yet).
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "lowBatteryAlert"

    property bool shown: false
    property int percent: 20
    property bool lowPowerOn: false
    readonly property real presence: present.value

    signal enableLowPower()
    signal dismissed()

    visible: shown || presence > 0.001

    SpringValue { id: present; preset: Motion.snappy }
    onShownChanged: {
        if (ShellState.reduceMotion)
            present.snapTo(shown ? 1 : 0)
        else
            present.animateTo(shown ? 1 : 0)
    }

    readonly property real cardWidth: 270
    readonly property real buttonHeight: 44

    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
        opacity: Motion.clamp(root.presence, 0, 1)
    }
    MouseArea { anchors.fill: parent; enabled: root.shown }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: root.cardWidth
        height: col.implicitHeight
        radius: Theme.radius.large
        color: Theme.secondaryBackground
        clip: true
        opacity: Motion.clamp(root.presence, 0, 1)
        scale: Motion.mix(1.1, 1.0, Motion.clamp(root.presence, 0, 1))

        Column {
            id: col
            width: parent.width

            Item {
                width: parent.width
                height: text.implicitHeight + 2 * Theme.spacing.l
                Column {
                    id: text
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: Theme.spacing.l
                        rightMargin: Theme.spacing.l
                    }
                    spacing: Theme.spacing.xs
                    ShellText {
                        objectName: "lowBatteryTitle"
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("%1% battery remaining").arg(root.percent)
                        font: Theme.headline
                        color: Theme.label
                    }
                    ShellText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.lowPowerOn ? qsTr("Low Power Mode is on.")
                                              : qsTr("Low Power Mode reduces background activity until you charge.")
                        font: Theme.footnote
                        color: Theme.secondaryLabel
                    }
                }
            }
            Rectangle { width: parent.width; height: 1; color: Theme.separator }
            Rectangle {
                objectName: "lowPowerButton"
                visible: !root.lowPowerOn
                width: parent.width
                height: visible ? root.buttonHeight : 0
                color: lpArea.pressed ? Theme.fill : "transparent"
                ShellText {
                    anchors.centerIn: parent
                    text: qsTr("Low Power Mode")
                    font: Theme.headline
                    color: Theme.accent
                }
                MouseArea {
                    id: lpArea
                    anchors.fill: parent
                    onClicked: {
                        Haptics.notification(Haptics.Success)
                        root.enableLowPower()
                    }
                }
            }
            Rectangle { visible: !root.lowPowerOn; width: parent.width; height: visible ? 1 : 0; color: Theme.separator }
            Rectangle {
                objectName: "lowBatteryDismiss"
                width: parent.width
                height: root.buttonHeight
                color: dismissArea.pressed ? Theme.fill : "transparent"
                ShellText {
                    anchors.centerIn: parent
                    text: qsTr("Close")
                    font: Theme.body
                    color: Theme.accent
                }
                MouseArea {
                    id: dismissArea
                    anchors.fill: parent
                    onClicked: root.dismissed()
                }
            }
        }
    }
}
