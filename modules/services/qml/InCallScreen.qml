// InCallScreen - dialing / connected call: who, how long, mute / keypad / speaker /
// hold, and the End button. Bound to Telephony; no input of its own besides taps.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "inCallScreen"

    property bool keypadOpen: false
    // The call is connected / being placed (not ringing): the controls rise in, staggered
    // behind the ringing screen fading out, instead of cross-fading on top of it.
    readonly property bool live: Telephony.callState !== "idle" && Telephony.callState !== "ringing"
    readonly property real headerReveal: headerSpring.value
    readonly property real controlsReveal: controlsSpring.value

    SpringValue { id: headerSpring; preset: Motion.smooth }
    SpringValue { id: controlsSpring; preset: Motion.standard }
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
    onLiveChanged: {
        if (live) {
            headerDelay.restart()
            controlsDelay.restart()
        } else {
            headerDelay.stop()
            controlsDelay.stop()
            headerSpring.snapTo(0)
            controlsSpring.snapTo(0)
        }
    }
    Component.onCompleted: {
        if (live) {
            headerSpring.snapTo(1)
            controlsSpring.snapTo(1)
        }
    }
    readonly property string caller: Telephony.currentName.length > 0 ? Telephony.currentName
        : (Telephony.currentNumber.length > 0 ? Telephony.currentNumber : qsTr("Unknown caller"))
    readonly property string status: {
        switch (Telephony.callState) {
        case "dialing": return qsTr("calling…")
        case "held": return qsTr("on hold")
        case "active": return durationText(Telephony.callDuration)
        default: return ""
        }
    }

    function durationText(seconds) {
        const h = Math.floor(seconds / 3600)
        const m = Math.floor((seconds % 3600) / 60)
        const s = seconds % 60
        const two = n => (n < 10 ? "0" : "") + n
        return h > 0 ? h + ":" + two(m) + ":" + two(s) : two(m) + ":" + two(s)
    }

    Column {
        id: header
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.safeArea.top + Theme.spacing.xxxl + Theme.spacing.s
        width: parent.width - 2 * Theme.margin * 2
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
            color: Theme.onWallpaper
            elide: Text.ElideMiddle
        }
        ShellText {
            objectName: "inCallStatus"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.status
            font: Theme.title3
            color: Theme.onWallpaperSecondary
        }
    }

    // Minimise: leave the call running and go home; the status bar pill brings it back.
    Rectangle {
        objectName: "inCallMinimize"
        x: Theme.margin
        y: Theme.safeArea.top + Theme.spacing.s
        width: 44
        height: 44
        radius: width / 2
        color: Qt.rgba(1, 1, 1, minimizeArea.pressed ? 0.28 : 0.16)
        opacity: root.headerReveal
        visible: root.live
        Icon {
            anchors.centerIn: parent
            name: "go-down-symbolic"
            size: Theme.iconSize.small
            color: Theme.onWallpaper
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

    // Button grid
    Grid {
        id: grid
        objectName: "callControls"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header.bottom
        anchors.topMargin: Theme.spacing.xxxl * 2
        columns: 2
        columnSpacing: CallStyle.gridColumnSpacing
        rowSpacing: CallStyle.gridRowSpacing
        visible: !root.keypadOpen
        opacity: root.controlsReveal
        transform: Translate { y: (1 - root.controlsReveal) * Theme.spacing.xxxl }

        CallButton {
            objectName: "muteButton"
            icon: "microphone-sensitivity-muted-symbolic"
            text: qsTr("mute")
            checked: Telephony.muted
            onClicked: Telephony.setMuted(!Telephony.muted)
        }
        CallButton {
            objectName: "keypadButton"
            icon: "input-dialpad-symbolic"
            text: qsTr("keypad")
            enabled: Telephony.callState === "active"
            onClicked: root.keypadOpen = true
        }
        CallButton {
            objectName: "speakerButton"
            icon: "audio-speakers-symbolic"
            text: qsTr("speaker")
            checked: Telephony.speaker
            onClicked: Telephony.setSpeaker(!Telephony.speaker)
        }
        CallButton {
            objectName: "holdButton"
            icon: Telephony.swapAvailable ? "view-refresh-symbolic" : "media-playback-pause-symbolic"
            text: Telephony.swapAvailable ? qsTr("swap") : qsTr("hold")
            checked: Telephony.onHold && !Telephony.swapAvailable
            // ModemManager cannot hold a single call: only offer it when it can work.
            enabled: Telephony.canHold
            onClicked: {
                if (!Telephony.hold(!Telephony.onHold))
                    Haptics.notification(Haptics.Error)
            }
        }
    }

    // DTMF keypad
    Item {
        id: keypad
        objectName: "dtmfKeypad"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header.bottom
        anchors.topMargin: Theme.spacing.xxl
        width: pad.width
        height: pad.height + typed.height + Theme.spacing.l
        visible: root.keypadOpen

        ShellText {
            id: typed
            objectName: "dtmfTyped"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: ""
            font: Theme.title2
            color: Theme.onWallpaper
        }
        Grid {
            id: pad
            anchors.top: typed.bottom
            anchors.topMargin: Theme.spacing.l
            columns: 3
            columnSpacing: CallStyle.keypadColumnSpacing
            rowSpacing: CallStyle.keypadRowSpacing
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
                delegate: Item {
                    required property string modelData
                    width: CallStyle.buttonSize
                    height: CallStyle.buttonSize
                    Rectangle {
                        anchors.fill: parent
                        radius: CallStyle.buttonSize / 2
                        color: key.pressed ? Theme.tileOn : Theme.tileOff
                        opacity: key.pressed ? 0.9 : 1
                    }
                    ShellText {
                        anchors.centerIn: parent
                        text: parent.modelData
                        font: Theme.title1
                        color: key.pressed ? Theme.tileGlyphOn : Theme.onWallpaper
                    }
                    MouseArea {
                        id: key
                        objectName: "key" + parent.modelData
                        anchors.fill: parent
                        onPressed: {
                            Haptics.selection()
                            Telephony.sendDtmf(parent.modelData)
                            typed.text = (typed.text + parent.modelData).slice(-CallStyle.maxTyped)
                        }
                    }
                }
            }
        }
    }

    // Hide the keypad link / End
    ShellText {
        id: hideKeypad
        objectName: "hideKeypad"
        visible: root.keypadOpen
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: endButton.top
        anchors.bottomMargin: Theme.spacing.xl
        text: qsTr("Hide")
        font: Theme.headline
        color: Theme.onWallpaper
        MouseArea {
            anchors.fill: parent
            anchors.margins: -Theme.spacing.m
            onClicked: root.keypadOpen = false
        }
    }

    Rectangle {
        id: endButton
        objectName: "endCallButton"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom + Theme.spacing.xxxl + Theme.spacing.xs
        width: CallStyle.buttonSize
        height: CallStyle.buttonSize
        radius: CallStyle.buttonSize / 2
        color: Theme.red
        scale: endArea.pressed ? 0.92 : 1.0
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Icon {
            anchors.centerIn: parent
            name: "call-stop-symbolic"
            size: Theme.iconSize.medium
            color: CallStyle.glyphOnTint
        }
        MouseArea {
            id: endArea
            anchors.fill: parent
            anchors.margins: -Theme.spacing.s
            onClicked: {
                Haptics.impact(Haptics.Medium)
                Telephony.hangup()
            }
        }
    }

    Connections {
        target: Telephony
        function onCallStateChanged() {
            if (Telephony.callState === "idle") {
                root.keypadOpen = false
                typed.text = ""
            }
        }
    }
}
