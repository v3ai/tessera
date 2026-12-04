// Tessera.Power / PowerLayer: power key, auto-lock, blanking, the power sheet,
// low-battery alerts and the incoming-call UI. Logic lives in PowerController
// (C++); this is its view.
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    id: root

    readonly property bool blanked: !ShellState.screenOn
    readonly property bool ringing: PowerController.incomingCall
    // Unlocked and ringing: a compact banner instead of the full-screen call view,
    // until the banner is tapped.
    property bool bannerExpanded: false
    property bool bannerDismissed: false
    readonly property bool useBanner: ringing && !ShellState.locked && !bannerExpanded

    // The slot z (90) sits below setup, keyboard and touches; the black cover
    // lives on the window's content item instead so a blanked screen is black
    // whatever the shell shows (core-request: dedicated top-most blank slot).
    readonly property Item coverParent: Window.window ? Window.window.contentItem : root

    Component.onCompleted: {
        PowerController.start()
        _lastLevel = Battery.level
        coverSpring.snapTo(blanked ? 1 : 0)
        findRingView()
    }
    function findRingView(): void {
        ringView = null
        const host = callView
        if (!host)
            return
        for (let i = 0; i < host.children.length; ++i) {
            if (host.children[i].objectName === "incomingCall")
                ringView = host.children[i]
        }
    }
    onCallViewChanged: findRingView()
    onRingingChanged: {
        bannerExpanded = false
        bannerDismissed = false
    }

    Connections {
        target: HardwareKeys
        function onPowerLongPress() {
            if (!ShellState.screenOn)
                return
            // voice.pressPower: holding power starts Vera (Tessera.Voice, registered as "Vera") and the
            // power menu moves to power + volume up. Without Vera (setting off, no speech engine, no
            // voice slot) the long press opens the power menu as it always did.
            // (handlesPowerButton is false while Vera is already up: a second long press is the power menu.)
            const vera = Registry.object("Vera")
            if (vera && vera.handlesPowerButton) {
                vera.open("button")
                return
            }
            ShellState.powerMenuOpen = true   // the sheet gives the Medium impact as it appears
        }
        // Power + volume up held together: the power menu, whatever voice.pressPower says.
        function onPowerVolumeUpLongPress() {
            if (!ShellState.screenOn)
                return
            ShellState.powerMenuOpen = true
        }
    }

    // Vera's overlay (listening, answering, ringing an alarm) keeps the screen awake: the locked 10 s idle
    // timeout must not blank it. One counted inhibit while ShellState.voiceOpen.
    property bool _voiceInhibit: false
    Connections {
        target: ShellState
        function onVoiceOpenChanged() {
            if (ShellState.voiceOpen && !root._voiceInhibit) {
                root._voiceInhibit = true
                PowerController.inhibitIdle()
            } else if (!ShellState.voiceOpen && root._voiceInhibit) {
                root._voiceInhibit = false
                PowerController.uninhibitIdle()
            }
        }
    }

    // ---- low battery: 20 % and 10 %, while discharging
    property real _lastLevel: 1
    Connections {
        target: Battery
        function onLevelChanged() {
            const l = Battery.level
            const prev = root._lastLevel
            root._lastLevel = l
            if (Battery.charging || Battery.pluggedIn || !Battery.present)
                return
            const marks = [0.2, 0.1]
            for (let i = 0; i < marks.length; ++i) {
                if (prev > marks[i] && l <= marks[i]) {
                    lowBattery.percent = Math.round(marks[i] * 100)
                    lowBattery.shown = true
                    Haptics.notification(Haptics.Warning)
                    return
                }
            }
        }
        function onChargingChanged() { if (Battery.charging) lowBattery.shown = false }
    }

    // ---- incoming call
    // The full-screen call UI (ringing: slide to answer; calls: in-call view) is mounted by the
    // shell in its "call" slot. Only when there is no such slot (module tests, tessera-shot
    // --component) does power instantiate one itself.
    readonly property var sharedCall: { Registry.names; return Registry.object("slot.call") }
    // `useBanner` is read by the shell to hide the shared overlay while the compact banner is up.
    readonly property Item callView: sharedCall ? sharedCall : callHost.item
    Loader {
        id: callHost
        anchors.fill: parent
        active: root.sharedCall === null
        visible: Telephony.callState !== "idle" && !root.useBanner
        sourceComponent: Component { CallOverlay { anchors.fill: parent } }
    }

    // The first power-key press silences the ring pattern.
    property Item ringView: null
    Binding {
        target: root.ringView
        property: "ringing"
        value: false
        when: PowerController.ringSilenced
        restoreMode: Binding.RestoreBindingOrValue
    }

    CallBanner {
        id: banner
        z: 2
        ringing: root.useBanner && !root.bannerDismissed
        name: Telephony.currentName
        number: Telephony.currentNumber
        onAccepted: Telephony.accept()
        onDeclined: Telephony.hangup()
        onDismissed: root.bannerDismissed = true
        onExpand: root.bannerExpanded = true
    }

    // Ring pattern for the banner (the full-screen view has its own).
    Timer {
        interval: 1600
        repeat: true
        triggeredOnStart: true
        running: root.useBanner && !PowerController.ringSilenced
        onTriggered: {
            Haptics.impact(Haptics.Heavy)
            ringPause.restart()
        }
    }
    Timer { id: ringPause; interval: 180; onTriggered: Haptics.impact(Haptics.Medium) }

    // ---- dim stage: a few seconds before auto-lock; any input brings it back
    Rectangle {
        objectName: "dimScrim"
        anchors.fill: parent
        color: "black"
        opacity: 0.6 * dimSpring.value
        visible: opacity > 0.001
        SpringValue { id: dimSpring; preset: Motion.smooth }
    }
    Connections {
        target: PowerController
        function onDimmedChanged() {
            const to = PowerController.dimmed ? 1 : 0
            if (ShellState.reduceMotion || to === 0)
                dimSpring.snapTo(0)
            else
                dimSpring.animateTo(1)
        }
    }

    // ---- power sheet
    PowerSheet {
        id: sheet
        anchors.fill: parent
        z: 3
    }

    // ---- low battery alert
    LowBatteryAlert {
        id: lowBattery
        objectName: "lowBatteryAlert"
        anchors.fill: parent
        z: 4
        lowPowerOn: ShellState.lowPowerMode
        onEnableLowPower: {
            ShellState.lowPowerMode = true
            shown = false
        }
        onDismissed: shown = false
    }

    // ---- blanked display
    // Black, fades in as the screen goes off, swallows input. PowerController
    // switches the panel itself (KMS DPMS / backlight) once the fade is done.
    Rectangle {
        id: blankCover
        objectName: "blankCover"
        parent: root.coverParent
        z: 100000
        anchors.fill: parent
        color: "black"
        visible: root.blanked
        opacity: Motion.clamp(coverSpring.value, 0, 1)
        MouseArea { anchors.fill: parent }
        SpringValue { id: coverSpring; preset: Motion.snappy }
    }
    // After waking: black fades out instead of a hard cut.
    Rectangle {
        id: wakeFade
        objectName: "wakeFade"
        parent: root.coverParent
        z: 100001
        anchors.fill: parent
        color: "black"
        opacity: Motion.clamp(wakeSpring.value, 0, 1)
        visible: opacity > 0.001
        SpringValue { id: wakeSpring; preset: Motion.smooth }
    }
    Connections {
        target: ShellState
        function onScreenOnChanged() {
            if (ShellState.screenOn) {
                coverSpring.snapTo(1)
                if (ShellState.reduceMotion) {
                    wakeSpring.snapTo(0)
                } else {
                    wakeSpring.snapTo(1)
                    wakeSpring.animateTo(0)
                }
            } else {
                wakeSpring.snapTo(0)
                if (ShellState.reduceMotion) {
                    coverSpring.snapTo(1)
                } else {
                    coverSpring.snapTo(0)
                    coverSpring.animateTo(1)
                }
            }
        }
    }
}
