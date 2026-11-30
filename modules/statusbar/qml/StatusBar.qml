// Tessera.StatusBar / StatusBar. See ../README.md for the contract.
//
// Left of the camera cutout: clock (or the call pill while a call is active).
// Right of it: privacy dots, indicators, cellular, wifi, battery. Nothing is
// ever placed under Theme.cutout. Fades out 1:1 while Control Center is pulled
// and is hidden while it is open or the foreground app is fullscreen.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    // Content colour. The band behind app windows is black (ARCHITECTURE.md),
    // so it is light on the wallpaper, lock screen and apps alike. A surface
    // that puts the bar over a light backdrop (a sheet, a future edge-to-edge
    // app) sets `lightBackdrop` and the content turns dark with a cross-fade.
    property bool lightBackdrop: false
    property color foreground: lightBackdrop ? "#000000" : Theme.onWallpaper
    Behavior on foreground { ColorAnimation { duration: Motion.normal } }
    // Privacy indicators and extra glyphs the services do not provide yet
    // (see docs/core-requests/statusbar.md); owners of those features set them.
    property bool cameraActive: false
    property bool microphoneActive: false
    property bool alarmSet: false
    property bool locationActive: false

    readonly property bool inCall: Telephony.callState === "active" || Telephony.callState === "dialing"
    readonly property bool hasCutout: Theme.cutout.width > 0
    readonly property real leftZoneWidth: hasCutout ? Theme.cutout.x : width / 2
    readonly property real rightZoneX: hasCutout ? Theme.cutout.x + Theme.cutout.width : width / 2
    readonly property bool privacyActive: cameraActive || microphoneActive
    readonly property bool cellularShown: !Network.airplaneMode && Telephony.available
    readonly property bool simMissing: Telephony.available && !Telephony.simPresent
    readonly property string technology: Telephony.technology.length > 0 ? Telephony.technology : Network.cellularTechnology
    readonly property int signalLevel: simMissing ? 0 : Math.max(0, Math.min(4, Math.ceil(Telephony.signalStrength * 4 - 0.05)))
    readonly property int wifiLevel: Math.max(1, Math.min(3, Math.ceil(Network.wifiStrength * 3 - 0.05)))
    readonly property int batteryPercent: Math.round(Battery.level * 100)

    // Fade driven by the Control Center pull: 1 -> 0 over the first half of it.
    readonly property real pullFade: ShellState.ccOpen ? 0 : Motion.clamp(1 - ShellState.ccProgress * 2, 0, 1)

    Item {
        id: bar
        objectName: "statusBar"
        width: parent.width
        height: Theme.statusBarHeight
        opacity: root.pullFade
        visible: !ShellState.ccOpen && !ShellState.appFullscreen && opacity > 0.001

        // ------------------------------------------------------------ left zone
        Item {
            id: leftZone
            objectName: "leftZone"
            x: 0
            width: root.leftZoneWidth
            height: parent.height

            ShellText {
                id: clock
                objectName: "clock"
                anchors.verticalCenter: parent.verticalCenter
                x: root.hasCutout ? (leftZone.width - width) / 2 : 28
                text: Clock.time
                font: Theme.statusBar
                color: root.foreground
                opacity: root.inCall ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }

            Rectangle {
                id: callPill
                objectName: "callPill"
                anchors.verticalCenter: parent.verticalCenter
                x: root.hasCutout ? Math.max(8, (leftZone.width - width) / 2) : 14
                height: 24
                width: Math.min(pillRow.implicitWidth + 16, leftZone.width - 12)
                radius: height / 2
                color: Theme.green
                opacity: root.inCall ? 1 : 0
                visible: opacity > 0.001
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                Row {
                    id: pillRow
                    anchors.centerIn: parent
                    spacing: 4
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "call-start-symbolic"
                        color: "#FFFFFF"
                        size: 13
                    }
                    ShellText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Telephony.callState === "dialing" ? qsTr("Calling") : qsTr("Call")
                        font: Theme.footnote
                        color: "#FFFFFF"
                    }
                }
            }
        }

        // ----------------------------------------------------------- right zone
        Item {
            id: rightZone
            objectName: "rightZone"
            x: root.rightZoneX
            width: root.width - root.rightZoneX
            height: parent.height

            Row {
                id: rightRow
                objectName: "rightRow"
                anchors.verticalCenter: parent.verticalCenter
                // Centred in the zone, but never wider than it.
                x: Math.max(4, (rightZone.width - width) / 2)
                spacing: 6

                // Privacy dots: camera green, microphone orange.
                Row {
                    objectName: "privacyDots"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    visible: root.privacyActive
                    Rectangle {
                        objectName: "cameraDot"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: Theme.green
                        visible: root.cameraActive
                    }
                    Rectangle {
                        objectName: "microphoneDot"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: Theme.orange
                        visible: root.microphoneActive
                    }
                }

                Icon {
                    objectName: "dndIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "weather-clear-night-symbolic"
                    size: 12
                    color: root.foreground
                    visible: ShellState.doNotDisturb
                }
                Icon {
                    objectName: "rotationLockIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "rotation-locked-symbolic"
                    size: 12
                    color: root.foreground
                    visible: ShellState.rotationLocked
                }
                Icon {
                    objectName: "alarmIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "alarm-symbolic"
                    size: 12
                    color: root.foreground
                    visible: root.alarmSet
                }
                Icon {
                    objectName: "locationIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "find-location-symbolic"
                    size: 12
                    color: root.foreground
                    visible: root.locationActive
                }
                Icon {
                    objectName: "airplaneIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    name: "airplane-mode-symbolic"
                    size: 14
                    color: root.foreground
                    visible: Network.airplaneMode
                }

                // Cellular: bars + technology, or "No SIM".
                Row {
                    objectName: "cellular"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    visible: root.cellularShown
                    SignalBars {
                        anchors.verticalCenter: parent.verticalCenter
                        level: root.signalLevel
                        color: root.foreground
                    }
                    ShellText {
                        objectName: "technology"
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.simMissing ? qsTr("No SIM") : root.technology
                        visible: text.length > 0
                        font: Theme.caption2
                        color: root.foreground
                    }
                }

                WifiGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    level: root.wifiLevel
                    color: root.foreground
                    visible: Network.wifiEnabled && Network.wifiConnected
                }

                // Battery: percent beside the glyph.
                Row {
                    objectName: "battery"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    visible: Battery.present
                    ShellText {
                        objectName: "batteryPercent"
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.batteryPercent + "%"
                        font: Theme.caption2
                        color: root.foreground
                    }
                    BatteryGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        level: Battery.level
                        charging: Battery.charging
                        lowPower: ShellState.lowPowerMode
                        color: root.foreground
                    }
                }
            }
        }
    }
}
