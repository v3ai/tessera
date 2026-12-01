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
    // `backdropLuminance` (0 black .. 1 white) is the real source: the shell
    // binds it to whatever sits behind the bar (see docs/core-requests/statusbar.md);
    // `lightBackdrop` follows it unless a surface sets it explicitly.
    property real backdropLuminance: 0
    property bool lightBackdrop: backdropLuminance > 0.6
    property color foreground: lightBackdrop ? "#000000" : Theme.onWallpaper
    Behavior on foreground { ColorAnimation { duration: Motion.normal } }
    // Privacy indicators and extra glyphs the services do not provide yet
    // (see docs/core-requests/statusbar.md); owners of those features set them.
    property bool cameraActive: false
    property bool microphoneActive: false
    property bool alarmSet: false
    property bool locationActive: false

    // Emitted when the bar is tapped (shell: scroll the foreground app to top).
    signal tapped()
    // Emitted when the call pill is tapped (shell: bring the in-call screen back).
    signal callPillTapped()

    // The app that owns calls: tapping the pill while the shell's in-call screen is parked opens
    // it (it shows the call it finds on the modem). The first installed id wins; without any,
    // the pill brings the shell's own in-call screen back.
    property var callApps: ["org.tessera.Phone", "org.tessera.mock.phone"]
    function returnToCall() {
        if (!Telephony.callScreenParked)
            return
        for (let i = 0; i < callApps.length; ++i)
            if (AppModel.indexOf(callApps[i]) >= 0 && AppModel.launch(callApps[i]))
                return
        Telephony.unparkCallScreen()
    }

    readonly property bool inCall: Telephony.callState === "active" || Telephony.callState === "dialing"
                                   || Telephony.callState === "held"
    function durationText(seconds) {
        const m = Math.floor(seconds / 60), s = seconds % 60
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
    }
    readonly property string callText: Telephony.callState === "dialing" ? qsTr("Calling")
        : Telephony.callState === "held" ? qsTr("On hold") : durationText(Telephony.callDuration)
    // 0 = clock, 1 = call pill; a spring so a call that ends mid-fade reverses smoothly.
    readonly property real callPresence: callSpring.value
    SpringValue { id: callSpring; preset: Motion.snappy; epsilon: 0.002 }
    onInCallChanged: callSpring.animateTo(inCall ? 1 : 0)
    Component.onCompleted: callSpring.snapTo(inCall ? 1 : 0)
    readonly property bool hasCutout: Theme.cutout.width > 0
    readonly property real leftZoneWidth: hasCutout ? Theme.cutout.x : width / 2
    readonly property real rightZoneX: hasCutout ? Theme.cutout.x + Theme.cutout.width : width / 2
    readonly property bool privacyActive: cameraActive || microphoneActive
    // Mirrors of the telephony state (bindings; tests and previews may override them).
    property bool telephonyAvailable: Telephony.available
    property bool simPresent: Telephony.simPresent
    readonly property bool cellularShown: !Network.airplaneMode && telephonyAvailable
    readonly property bool simMissing: telephonyAvailable && !simPresent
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
        // hidden under the power sheet as well (overlays spec 8.2)
        visible: !ShellState.ccOpen && !ShellState.appFullscreen && !ShellState.powerMenuOpen && opacity > 0.001

        TapHandler {
            id: barTap
            objectName: "barTap"
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: root.tapped()
        }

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
                opacity: 1 - root.callPresence
                scale: Motion.mix(1, 0.9, root.callPresence)
            }

            Rectangle {
                id: pill
                objectName: "callPill"
                property real pressedScale: 1
                Behavior on pressedScale { SpringBehavior { preset: Motion.snappy } }
                anchors.verticalCenter: parent.verticalCenter
                x: root.hasCutout ? Math.max(8, (leftZone.width - width) / 2) : 14
                height: 24
                width: Math.min(pillRow.implicitWidth + 16, leftZone.width - 12)
                radius: height / 2
                color: Theme.green
                opacity: root.callPresence
                scale: Motion.mix(0.9, 1, root.callPresence) * pressedScale
                visible: root.inCall || opacity > 0.001

                TapHandler {
                    objectName: "callPillTap"
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onPressedChanged: if (pressed) pill.pressedScale = 0.94; else pill.pressedScale = 1
                    onTapped: {
                        Haptics.impact(Haptics.Light)
                        root.callPillTapped()
                        root.returnToCall()
                    }
                }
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
                        objectName: "callText"
                        text: root.callText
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
                spacing: 4

                // Privacy dots: camera green, microphone orange.
                Row {
                    objectName: "privacyDots"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    visible: cameraDot.active || microphoneDot.active
                    Presence {
                        id: cameraDot
                        objectName: "cameraDot"
                        anchors.verticalCenter: parent.verticalCenter
                        shown: root.cameraActive
                        Rectangle { width: 7; height: 7; radius: 3.5; color: Theme.green }
                    }
                    Presence {
                        id: microphoneDot
                        objectName: "microphoneDot"
                        anchors.verticalCenter: parent.verticalCenter
                        shown: root.microphoneActive
                        Rectangle { width: 7; height: 7; radius: 3.5; color: Theme.orange }
                    }
                }

                Presence {
                    objectName: "dndIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: ShellState.doNotDisturb
                    IndicatorGlyph { kind: "moon"; color: root.foreground }
                }
                Presence {
                    objectName: "rotationLockIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: ShellState.rotationLocked
                    IndicatorGlyph { kind: "rotationLock"; color: root.foreground }
                }
                Presence {
                    objectName: "alarmIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: root.alarmSet
                    IndicatorGlyph { kind: "alarm"; color: root.foreground }
                }
                Presence {
                    objectName: "locationIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: root.locationActive
                    IndicatorGlyph { kind: "location"; color: root.foreground }
                }
                Presence {
                    objectName: "airplaneIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: Network.airplaneMode
                    IndicatorGlyph { kind: "airplane"; color: root.foreground }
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
