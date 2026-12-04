// InCallScreen - dialing / connected call (apps-comm spec 3.7): who, how long, a 3 x 2
// button grid (speaker, mute, keypad / hold, End, message), an in-call keypad and the
// "Call Ended" state. Bound to Telephony; no input of its own besides taps.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "inCallScreen"

    property bool keypadOpen: false
    // Set by CallOverlay while the screen lingers after the call ended (1.2 s).
    property bool ended: false
    // Failure reason shown instead of "Call Ended" ("Call Failed", ...), cleared per call.
    property string endReason: ""
    // The last URI the Message button opened (tests; a real handler gets it too).
    property string lastMessageUri: ""

    // The call is connected / being placed (not ringing): the controls rise in, staggered
    // behind the ringing screen fading out, instead of cross-fading on top of it.
    readonly property bool live: Telephony.callState !== "idle" && Telephony.callState !== "ringing"
    readonly property bool showing: live || ended
    readonly property real headerReveal: headerSpring.value
    readonly property real controlsReveal: controlsSpring.value
    readonly property real keypadReveal: keypadSpring.value

    SpringValue { id: headerSpring; preset: Motion.smooth }
    SpringValue { id: controlsSpring; preset: Motion.standard }
    SpringValue { id: keypadSpring; preset: Motion.snappy }
    SpringValue { id: nameLift; preset: Motion.smooth }
    onKeypadOpenChanged: {
        const t = keypadOpen ? 1 : 0
        if (ShellState.reduceMotion) { keypadSpring.snapTo(t); nameLift.snapTo(t) }
        else { keypadSpring.animateTo(t); nameLift.animateTo(t) }
    }
    Timer {
        id: headerDelay
        interval: Motion.instant
        onTriggered: headerSpring.animateTo(1)
    }
    Timer {
        id: controlsDelay
        interval: Motion.fast
        onTriggered: controlsSpring.animateTo(1)
    }
    onEndedChanged: if (ended) flashIn.restart()
    onShowingChanged: {
        if (showing) {
            headerDelay.restart()
            controlsDelay.restart()
        } else {
            // the overlay flips `ended` on right after the call state goes idle: only
            // reset once that turn is over and nothing holds the screen
            Qt.callLater(root._resetIfGone)
        }
    }
    function _resetIfGone(): void {
        if (showing)
            return
        headerDelay.stop()
        controlsDelay.stop()
        headerSpring.snapTo(0)
        controlsSpring.snapTo(0)
    }
    Component.onCompleted: {
        _prevState = Telephony.callState
        if (showing) {
            headerSpring.snapTo(1)
            controlsSpring.snapTo(1)
        }
    }

    // Who: kept through the ended state (the modem forgets the call at once).
    property string _prevState: ""
    property string _lastName: ""
    property string _lastNumber: ""
    readonly property string callerName: live ? Telephony.currentName : _lastName
    readonly property string callerNumber: live ? Telephony.currentNumber : _lastNumber
    readonly property bool knownContact: callerName.length > 0
    readonly property string caller: callerName.length > 0 ? callerName
        : (callerNumber.length > 0 ? callerNumber : qsTr("Unknown caller"))
    readonly property string status: {
        if (ended)
            return endReason.length > 0 ? endReason : qsTr("Call Ended")
        switch (Telephony.callState) {
        case "dialing": return qsTr("calling…")
        case "held": return qsTr("on hold")
        case "active": return durationText(Telephony.callDuration)
        default: return ""
        }
    }

    function durationText(seconds: var): var {
        const h = Math.floor(seconds / 3600)
        const m = Math.floor((seconds % 3600) / 60)
        const s = seconds % 60
        const two = n => (n < 10 ? "0" : "") + n
        return h > 0 ? h + ":" + two(m) + ":" + two(s) : two(m) + ":" + two(s)
    }
    function initials(name: var): var {
        const parts = name.trim().split(/\s+/).filter(p => p.length > 0)
        if (parts.length === 0) return ""
        const first = parts[0][0]
        const last = parts.length > 1 ? parts[parts.length - 1][0] : ""
        return (first + last).toUpperCase()
    }
    // Message: hand the number to the SMS app; the call keeps running behind the
    // status-bar pill.
    function openMessage(): void {
        const number = callerNumber
        if (number.length === 0)
            return
        const uri = "sms:" + number
        lastMessageUri = uri
        const handler = AppModel.handlerFor("x-scheme-handler/sms")
        let ok = false
        if (handler.length > 0)
            ok = AppModel.launchWithUrl(handler, uri)
        else if (AppModel.indexOf("org.tessera.Messages") >= 0)
            ok = AppModel.launchWithUrl("org.tessera.Messages", uri)
        else if (AppModel.indexOf("org.tessera.mock.messages") >= 0)
            ok = AppModel.launch("org.tessera.mock.messages")
        if (ok)
            Telephony.parkCallScreen()
        else
            Haptics.notification(Haptics.Error)
    }

    // Geometry (spec 3.7): columns at W/2 -/+ 106, row 2 centre at H - 113, row 1 112 above.
    readonly property real colLeft: width / 2 - CallStyle.columnPitch
    readonly property real colMid: width / 2
    readonly property real colRight: width / 2 + CallStyle.columnPitch
    readonly property real row2Y: height - CallStyle.bottomRowInset
    readonly property real row1Y: row2Y - CallStyle.rowPitch
    readonly property real topInset: Theme.safeArea.top

    // Background: darkened indigo -> blue.
    Rectangle {
        objectName: "inCallBackground"
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: CallStyle.backgroundTop }
            GradientStop { position: 1; color: CallStyle.backgroundBottom }
        }
    }

    // Collapse: leave the call running and go home; the status bar pill brings it back.
    Rectangle {
        objectName: "inCallMinimize"
        x: Theme.margin
        y: root.topInset + Theme.spacing.s
        width: CallStyle.collapseSize
        height: CallStyle.collapseSize
        radius: width / 2
        color: minimizeArea.pressed ? CallStyle.buttonRestPressed : CallStyle.buttonRest
        opacity: root.headerReveal
        visible: root.live
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Minimise call")
        Icon {
            anchors.centerIn: parent
            name: "go-down-symbolic"
            size: CallStyle.collapseGlyph
            color: CallStyle.glyphOnTint
        }
        MouseArea {
            id: minimizeArea
            anchors.fill: parent
            anchors.margins: -Theme.spacing.xs
            onClicked: {
                Haptics.selection()
                Telephony.parkCallScreen()
                ShellState.goHome()
            }
        }
    }

    // Avatar (known contacts only), hidden behind the keypad.
    Rectangle {
        id: avatar
        objectName: "inCallAvatar"
        visible: root.knownContact && opacity > 0.01
        width: CallStyle.inCallAvatar
        height: width
        radius: width / 2
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.topInset + CallStyle.inCallAvatarTop
        color: CallStyle.buttonRest
        opacity: root.headerReveal * (1 - root.keypadReveal)
        ShellText {
            anchors.centerIn: parent
            text: root.initials(root.callerName)
            font: Theme.title1
            color: CallStyle.glyphOnTint
        }
    }

    Column {
        id: header
        anchors.horizontalCenter: parent.horizontalCenter
        // below the avatar (or where it would be), lifted to y 40 while the keypad is open
        readonly property real restY: root.topInset + CallStyle.inCallAvatarTop
                                      + (root.knownContact ? CallStyle.inCallAvatar + Theme.spacing.l
                                                           : CallStyle.inCallAvatar / 2)
        y: Motion.mix(restY, root.topInset + CallStyle.nameKeypadY, nameLift.value)
        width: parent.width - 2 * 24
        spacing: Theme.spacing.xs
        opacity: root.headerReveal
        // Settles upward into place from the lower ringing-screen position.
        transform: Translate { y: (1 - root.headerReveal) * Theme.spacing.xxl }

        ShellText {
            objectName: "inCallName"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.caller
            font: Theme.title1
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: CallStyle.nameMinPixelSize
            elide: Text.ElideRight
            color: CallStyle.glyphOnTint
        }
        Item {
            id: statusWrap
            width: parent.width
            height: statusText.implicitHeight
            // state changes (calling -> 00:00 -> on hold -> Call Ended) fade in; timer ticks do not
            property real flash: 1
            NumberAnimation {
                id: flashIn
                target: statusWrap; property: "flash"; from: 0.2; to: 1
                duration: Math.round(CallStyle.statusFadeMs * Motion.timeScale)
            }
            ShellText {
                id: statusText
                objectName: "inCallStatus"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.status
                font: Theme.body
                color: CallStyle.statusText
                opacity: statusWrap.flash * (1 - root.keypadReveal * (typed.text.length > 0 ? 1 : 0))
            }
            // Typed DTMF digits replace the status line (grow from the right, elide at the start).
            ShellText {
                id: typed
                objectName: "dtmfTyped"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideLeft
                text: ""
                font: Theme.title2
                color: CallStyle.glyphOnTint
                visible: root.keypadOpen && text.length > 0
            }
        }
    }

    // ---------------------------------------------------------------- button grid
    Item {
        id: grid
        objectName: "callControls"
        anchors.fill: parent
        opacity: root.controlsReveal
        enabled: !root.ended
        transform: Translate { y: (1 - root.controlsReveal) * Theme.spacing.xxxl }

        // the five non-End buttons cross-fade with the keypad
        Item {
            id: fiveButtons
            anchors.fill: parent
            opacity: 1 - root.keypadReveal
            visible: opacity > 0.01
            enabled: !root.keypadOpen

            CallButton {
                objectName: "callSpeaker"
                readonly property int row: 0
                readonly property int column: 0
                x: root.colLeft - width / 2
                y: root.row1Y - height / 2
                icon: "audio-speakers-symbolic"
                text: qsTr("speaker")
                checked: Telephony.speaker
                onClicked: Telephony.setSpeaker(!Telephony.speaker)
            }
            CallButton {
                objectName: "callMute"
                readonly property int row: 0
                readonly property int column: 1
                x: root.colMid - width / 2
                y: root.row1Y - height / 2
                icon: "microphone-sensitivity-muted-symbolic"
                text: qsTr("mute")
                checked: Telephony.muted
                onClicked: Telephony.setMuted(!Telephony.muted)
            }
            CallButton {
                objectName: "callKeypad"
                readonly property int row: 0
                readonly property int column: 2
                x: root.colRight - width / 2
                y: root.row1Y - height / 2
                icon: "input-dialpad-symbolic"
                text: qsTr("keypad")
                enabled: Telephony.callState === "active"
                onClicked: root.keypadOpen = true
            }
            CallButton {
                objectName: "callHold"
                readonly property int row: 1
                readonly property int column: 0
                x: root.colLeft - width / 2
                y: root.row2Y - height / 2
                icon: Telephony.swapAvailable ? "view-refresh-symbolic" : "media-playback-pause-symbolic"
                text: Telephony.swapAvailable ? qsTr("swap") : qsTr("hold")
                checked: Telephony.onHold && !Telephony.swapAvailable
                // ModemManager cannot hold a single call: shown, but disabled.
                enabled: Telephony.canHold
                onClicked: {
                    if (!Telephony.hold(!Telephony.onHold))
                        Haptics.notification(Haptics.Error)
                }
            }
            CallButton {
                objectName: "callMessage"
                readonly property int row: 1
                readonly property int column: 2
                x: root.colRight - width / 2
                y: root.row2Y - height / 2
                icon: "mail-send-symbolic"
                text: qsTr("message")
                enabled: root.callerNumber.length > 0
                onClicked: root.openMessage()
            }
        }

        // End: red, no label, the handset turned down.
        CallButton {
            objectName: "callEnd"
            readonly property int row: 1
            readonly property int column: 1
            x: root.colMid - width / 2
            y: root.row2Y - height / 2
            icon: "call-stop-symbolic"
            text: ""
            checked: false
            Accessible.name: qsTr("End call")
            // red disc instead of the translucent one
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.red
                scale: parent.pressed ? 0.92 : 1
                opacity: parent.pressed ? 0.85 : 1
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                Icon {
                    anchors.centerIn: parent
                    name: "call-stop-symbolic"   // the handset turned down
                    size: CallStyle.inCallGlyph
                    color: CallStyle.glyphOnTint
                }
            }
            onClicked: {
                Haptics.impact(Haptics.Light)
                Telephony.hangup()
            }
        }

        // "Hide" to the right of End while the keypad is open.
        ShellText {
            id: hideKeypad
            objectName: "hideKeypad"
            visible: root.keypadReveal > 0.01
            opacity: root.keypadReveal
            x: root.colRight - width / 2
            y: root.row2Y - height / 2
            text: qsTr("Hide")
            font: Theme.body
            color: CallStyle.glyphOnTint
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Theme.spacing.m
                enabled: root.keypadOpen
                onClicked: root.keypadOpen = false
            }
        }

        // ---------------------------------------------------------- DTMF keypad
        Item {
            id: keypad
            objectName: "dtmfKeypad"
            anchors.fill: parent
            visible: root.keypadReveal > 0.01
            opacity: root.keypadReveal
            enabled: root.keypadOpen

            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
                delegate: Item {
                    id: keyItem
                    required property string modelData
                    required property int index
                    readonly property int keyRow: Math.floor(index / 3)
                    readonly property int keyCol: index % 3
                    width: CallStyle.keySize
                    height: CallStyle.keySize
                    x: root.colMid + (keyCol - 1) * CallStyle.columnPitch - width / 2
                    // the bottom key row sits where the top button row was
                    y: root.row1Y - (3 - keyRow) * CallStyle.keyRowPitch - height / 2
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: key.pressed ? CallStyle.buttonRestPressed : CallStyle.buttonRest
                        scale: key.pressed ? 0.92 : 1
                        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                    }
                    ShellText {
                        anchors.centerIn: parent
                        text: keyItem.modelData
                        font: Theme.title1
                        color: CallStyle.glyphOnTint
                    }
                    MouseArea {
                        id: key
                        objectName: "key" + keyItem.modelData
                        anchors.fill: parent
                        onPressed: {
                            Haptics.selection()
                            Telephony.sendDtmf(keyItem.modelData)
                            typed.text = (typed.text + keyItem.modelData).slice(-CallStyle.maxTyped)
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: Telephony
        function onCurrentCallChanged() {
            if (root.live) {
                if (Telephony.currentNumber.length > 0 || Telephony.currentName.length > 0) {
                    root._lastName = Telephony.currentName
                    root._lastNumber = Telephony.currentNumber
                }
            }
        }
        function onCallStateChanged() {
            const prev = root._prevState
            root._prevState = Telephony.callState
            if (root.showing && Telephony.callState !== prev)
                flashIn.restart()
            // connected: one success tap
            if (Telephony.callState === "active" && prev === "dialing")
                Haptics.notification(Haptics.Success)
            // a new call starts with the button grid, never a left-over keypad
            if (prev === "idle" && Telephony.callState !== "idle") {
                root.keypadOpen = false
                keypadSpring.snapTo(0)
                nameLift.snapTo(0)
                typed.text = ""
            }
            if (root.live) {
                root._lastName = Telephony.currentName
                root._lastNumber = Telephony.currentNumber
                if (Telephony.callState === "dialing")
                    root.endReason = ""
            }
            if (Telephony.callState === "idle") {
                root.keypadOpen = false
                typed.text = ""
            }
        }
    }
}
