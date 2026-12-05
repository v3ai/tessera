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

    // Content colour: light by default; over a light backdrop `lightBackdrop`
    // turns it dark with a cross-fade. `backdropLuminance` (0 black .. 1 white)
    // is the default source: the shell binds it to whatever sits behind the bar
    // (see docs/core-requests/statusbar.md). Over an app at rest the shell sets
    // `lightBackdrop` from the app's style instead (Kit apps report one, other
    // clients get the luminance of the strip above them; ARCHITECTURE.md).
    property real backdropLuminance: 0
    property bool lightBackdrop: backdropLuminance > 0.6
    property color foreground: lightBackdrop ? "#000000" : Theme.onWallpaper
    Behavior on foreground { ColorAnimation { duration: Motion.normal } }
    // Privacy indicators and extra glyphs the services do not provide yet
    // (see docs/core-requests/statusbar.md); owners of those features set them.
    property bool cameraActive: false
    property bool microphoneActive: false
    property bool alarmSet: false            // shown in the Control Center status row, not here
    property bool locationActive: false

    // Emitted when the bar is tapped (shell: scroll the foreground app to top).
    signal tapped()
    // Emitted when the call pill is tapped (shell: bring the in-call screen back).
    signal callPillTapped()

    // The app that owns calls: tapping the pill while the shell's in-call screen is parked opens
    // it (it shows the call it finds on the modem). The first installed id wins; without any,
    // the pill brings the shell's own in-call screen back.
    property var callApps: ["org.tessera.Phone", "org.tessera.mock.phone"]
    function returnToCall(): void {
        if (!Telephony.callScreenParked)
            return
        for (let i = 0; i < callApps.length; ++i)
            if (AppModel.indexOf(callApps[i]) >= 0 && AppModel.launch(callApps[i]))
                return
        Telephony.unparkCallScreen()
    }

    readonly property bool inCall: Telephony.callState === "active" || Telephony.callState === "dialing"
                                   || Telephony.callState === "held"
    function durationText(seconds: var): var {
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
    // Centred cutouts (notch, waterdrop, a punch-hole in the middle) split the bar into a left and
    // a right ear. A cutout near a side edge (an off-centre punch-hole) leaves one ear too narrow
    // for the clock: then that side's content moves to the open side of the hole and the other
    // ear takes the rest, so nothing is ever drawn under the cutout.
    readonly property real minEarWidth: 76
    readonly property real cutoutRight: Theme.cutout.x + Theme.cutout.width
    readonly property bool cutoutAtLeft: hasCutout && Theme.cutout.x < minEarWidth && cutoutRight < width / 2
    readonly property bool cutoutAtRight: hasCutout && !cutoutAtLeft && width - cutoutRight < minEarWidth && Theme.cutout.x > width / 2
    // Left ear: clock side. Right ear: indicators.
    readonly property real leftZoneX: cutoutAtLeft ? cutoutRight : 0
    readonly property real leftZoneWidth: !hasCutout ? width / 2
        : cutoutAtLeft ? (width - cutoutRight) * 0.4
        : cutoutAtRight ? Theme.cutout.x * 0.4
        : Theme.cutout.x
    readonly property real rightZoneX: !hasCutout ? width / 2
        : cutoutAtLeft ? cutoutRight + leftZoneWidth
        : cutoutAtRight ? leftZoneWidth
        : cutoutRight
    readonly property real rightZoneWidth: cutoutAtRight ? Theme.cutout.x - leftZoneWidth : width - rightZoneX
    // Margin of the right ear's content from the end of its zone (the screen edge, or the hole).
    readonly property real rightZoneMargin: cutoutAtRight ? earPadding : Math.max(earPadding, sideInset - 8)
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
    // Settings "battery percentage" (default on; no settings key yet, see core-request).
    property bool showBatteryPercent: true

    // ---- locked / cover sheet (lockscreen spec 18, SB-1): the big clock is on
    // screen, so the left ear names the network instead of repeating the time.
    // A call keeps its pill and time.
    readonly property bool carrierMode: (ShellState.locked || ShellState.ncOpen) && !inCall
    property string carrierName: Telephony.operatorName
    readonly property string carrierText: Network.airplaneMode ? ""
        : (telephonyAvailable && !simPresent) ? qsTr("No SIM")
        : (telephonyAvailable && carrierName.length > 0) ? carrierName
        : telephonyAvailable ? qsTr("Mobile")
        : wifiShown ? Network.wifiSsid : ""

    // ---- fixed styles (foundations 3.6, F-21): the bar never follows the text
    // size setting, and the clock uses tabular figures so it does not jitter.
    readonly property real fixedClockSize: 16
    readonly property real fixedClockSpacing: -0.2
    readonly property real fixedSmallSize: 11
    readonly property real fixedCarrierSize: 15

    // ---- layout (spec 3.1)
    // Vertical centre of the content: one point below the middle of the bar, or what the
    // device profile says (`statusBarContentY`, for a panel whose cutout or corners need
    // the row lower).
    readonly property real contentCentreY: Theme.statusBarContentY
    readonly property real edgeInset: 20
    readonly property real rightGap: 7
    // Rounded display corners: at height y the screen starts this far in from its side.
    function cornerInset(y: var): var {
        const r = Theme.displayCornerRadius
        if (r <= 0 || y >= r)
            return 0
        return r - Math.sqrt(r * r - (r - y) * (r - y))
    }
    // Tallest glyph of the row (14 pt) around the centre line.
    readonly property real contentTop: contentCentreY - 7
    readonly property real cornerClearance: 8
    // Distance the content keeps from the left and right screen edges: the edge inset, or
    // more where the display's corner is still curving at the height of the content.
    readonly property real sideInset: Math.max(edgeInset, cornerInset(contentTop) + cornerClearance)
    readonly property real earPadding: 12
    readonly property bool wifiShown: Network.wifiEnabled && Network.wifiConnected
    readonly property bool technologyWanted: cellularShown && !simMissing && !wifiShown
                                             && Network.cellularEnabled && technology.length > 0
    // Overflow (spec 3.2): drop the technology label, then move the privacy dot to
    // the left ear, then draw Wi-Fi with two arcs. Battery and cellular never drop.
    readonly property real rightAvailable: rightZoneWidth - earPadding - rightZoneMargin
    function _rightWidth(withTech: var, withPrivacy: var, wifiArcs: var): var {
        const items = []
        if (withPrivacy && privacyActive) items.push(6)
        if (Network.airplaneMode) items.push(14)
        if (cellularShown) items.push(simMissing ? 40 : 18)
        if (withTech && technologyWanted) items.push(technology.length * 7)
        if (wifiShown) items.push(wifiArcs >= 3 ? 16 : 12)
        if (Battery.present) items.push(27)
        let w = 0
        for (let i = 0; i < items.length; ++i) w += items[i]
        return w + Math.max(0, items.length - 1) * rightGap
    }
    readonly property bool dropTechnology: _rightWidth(true, true, 3) > rightAvailable
    readonly property bool privacyInLeftEar: _rightWidth(false, true, 3) > rightAvailable
    readonly property bool wifiTwoArcs: _rightWidth(false, false, 3) > rightAvailable
    // In a call the pill alternates between the call text and the clock every 4 s.
    property real durationShown: 1
    Behavior on durationShown { NumberAnimation { duration: Math.round(300 * Motion.timeScale) } }
    Timer {
        interval: 4000
        repeat: true
        running: root.inCall && Telephony.callState === "active"
        onRunningChanged: if (!running) root.durationShown = 1
        onTriggered: root.durationShown = root.durationShown > 0.5 ? 0 : 1
    }

    // Fade driven by the Control Center pull: 1 -> 0 over the first half of it.
    readonly property real pullFade: ShellState.ccOpen ? 0 : Motion.clamp(1 - ShellState.ccProgress * 2, 0, 1)
    // Home Screen edit mode puts its "+" and "Done" buttons in the status band: the bar steps aside
    // while the home screen is the one being edited (not over an app, not on the lock screen).
    readonly property bool editHidden: ShellState.editMode && !ShellState.appVisible && !ShellState.locked
    property real editFade: editHidden ? 0 : 1
    Behavior on editFade { NumberAnimation { duration: Motion.fast } }

    Item {
        id: bar
        objectName: "statusBar"
        width: parent.width
        height: Theme.statusBarHeight
        opacity: root.pullFade * root.editFade
        // hidden under the power sheet as well (overlays spec 8.2)
        visible: !ShellState.ccOpen && !ShellState.appFullscreen && !ShellState.powerMenuOpen && opacity > 0.001

        TapHandler {
            id: barTap
            objectName: "barTap"
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: root.tapped()
        }

        // ------------------------------------------------------------ left ear
        Item {
            id: leftZone
            objectName: "leftZone"
            x: root.leftZoneX
            width: root.leftZoneWidth
            height: parent.height

            // Clock, then one mode glyph 4 pt right of it (DND wins over location),
            // and the privacy dot when the right ear overflows. Centred in the ear.
            Row {
                id: leftGroup
                objectName: "leftGroup"
                y: root.contentCentreY - height / 2
                x: root.cutoutAtLeft ? root.earPadding
                   : root.hasCutout ? Math.max(root.sideInset, (leftZone.width - width) / 2) : Math.max(28, root.sideInset)
                spacing: 4

                Item {
                    id: clockBox
                    width: root.carrierMode ? carrierLabel.implicitWidth
                         : Math.max(clock.implicitWidth, root.inCall ? callText.implicitWidth : 0)
                    height: clock.implicitHeight
                    // Call pill: a green capsule behind the clock (spec 3.5).
                    Rectangle {
                        id: pill
                        objectName: "callPill"
                        property real pressedScale: 1
                        Behavior on pressedScale { SpringBehavior { preset: Motion.snappy } }
                        anchors.centerIn: parent
                        height: 24
                        width: Math.min(clockBox.width + 16, leftZone.width - 2 * 6)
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
                    }
                    ShellText {
                        id: clock
                        objectName: "clock"
                        anchors.centerIn: parent
                        text: Clock.time
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fixedClockSize
                        font.weight: Font.DemiBold
                        font.letterSpacing: root.fixedClockSpacing
                        font.features: { "tnum": 1 }
                        color: root.inCall ? Theme.onWallpaper : root.foreground
                        opacity: 1 - root.callPresence * root.durationShown
                        visible: !root.carrierMode
                    }
                    ShellText {
                        id: carrierLabel
                        objectName: "carrierLabel"
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.carrierMode
                        text: root.carrierText
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fixedCarrierSize
                        font.weight: Font.DemiBold
                        color: root.foreground
                    }
                    // Call duration (or "Calling" / "On hold") alternating with the clock.
                    ShellText {
                        id: callText
                        objectName: "callText"
                        anchors.centerIn: parent
                        text: root.callText
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fixedClockSize
                        font.weight: Font.DemiBold
                        font.letterSpacing: root.fixedClockSpacing
                        font.features: { "tnum": 1 }
                        color: Theme.onWallpaper
                        opacity: root.callPresence * root.durationShown
                        visible: opacity > 0.001
                    }
                }

                Presence {
                    objectName: "dndIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: ShellState.doNotDisturb
                    IndicatorGlyph { kind: "moon"; color: root.foreground }
                }
                Presence {
                    objectName: "locationIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: root.locationActive && !ShellState.doNotDisturb
                    IndicatorGlyph { kind: "location"; color: root.foreground }
                }
                Loader {
                    objectName: "privacyLeftSlot"
                    anchors.verticalCenter: parent.verticalCenter
                    active: root.privacyInLeftEar && root.privacyActive
                    sourceComponent: privacyDotComponent
                }
            }
        }

        // ----------------------------------------------------------- right ear
        Item {
            id: rightZone
            objectName: "rightZone"
            x: root.rightZoneX
            width: root.rightZoneWidth
            height: parent.height

            Row {
                id: rightRow
                objectName: "rightRow"
                y: root.contentCentreY - height / 2
                // Centred in the ear, never closer than the edge inset.
                x: Math.max(4, Math.min((rightZone.width - width) / 2, rightZone.width - width - (root.cutoutAtRight ? root.earPadding : root.sideInset)))
                spacing: root.rightGap

                // Privacy dot: green camera wins over orange microphone.
                Loader {
                    objectName: "privacyDots"
                    anchors.verticalCenter: parent.verticalCenter
                    active: root.privacyActive && !root.privacyInLeftEar
                    visible: active
                    sourceComponent: privacyDotComponent
                }

                // Airplane replaces the bars.
                Presence {
                    objectName: "airplaneIndicator"
                    anchors.verticalCenter: parent.verticalCenter
                    shown: Network.airplaneMode
                    IndicatorGlyph { kind: "airplane"; color: root.foreground }
                }

                // Cellular: bars, or "No SIM".
                Item {
                    id: cellular
                    objectName: "cellular"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.cellularShown
                    width: root.simMissing ? noSim.implicitWidth : bars.implicitWidth
                    height: 12
                    SignalBars {
                        id: bars
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.simMissing
                        level: root.signalLevel
                        color: root.foreground
                    }
                    ShellText {
                        id: noSim
                        objectName: "noSim"
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.simMissing
                        text: qsTr("No SIM")
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fixedSmallSize
                        color: root.foreground
                    }
                }

                // Technology label only without Wi-Fi, with mobile data on, if it fits.
                ShellText {
                    id: tech
                    objectName: "technology"
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.technology
                    visible: root.technologyWanted && !root.dropTechnology
                    font.family: Theme.fontFamily
                    font.pixelSize: root.fixedSmallSize
                    font.weight: Font.DemiBold
                    color: root.foreground
                }

                WifiGlyph {
                    id: wifi
                    anchors.verticalCenter: parent.verticalCenter
                    level: root.wifiLevel
                    arcs: root.wifiTwoArcs ? 2 : 3
                    color: root.foreground
                    visible: root.wifiShown
                }

                // Battery with the percentage inside.
                Item {
                    objectName: "battery"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Battery.present
                    width: batteryGlyph.implicitWidth
                    height: batteryGlyph.implicitHeight
                BatteryGlyph {
                    id: batteryGlyph
                    level: Battery.level
                    charging: Battery.charging
                    lowPower: ShellState.lowPowerMode
                    showPercent: root.showBatteryPercent
                    color: root.foreground
                    knockColor: root.lightBackdrop ? Theme.onWallpaper : "#000000"
                }
                }
            }
        }
    }

    Component {
        id: privacyDotComponent
        Item {
            width: 6
            height: 6
            Rectangle {
                objectName: root.cameraActive ? "cameraDot" : "microphoneDot"
                anchors.fill: parent
                radius: 3
                color: root.cameraActive ? Theme.green : Theme.orange
            }
        }
    }
}
