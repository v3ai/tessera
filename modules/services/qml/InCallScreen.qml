// InCallScreen - dialing / connected call: who, how long, mute / keypad / speaker /
// hold, and the End button. Bound to Telephony; no input of its own besides taps.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "inCallScreen"

    property bool keypadOpen: false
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
        anchors.topMargin: Theme.safeArea.top + 40
        width: parent.width - 2 * Theme.margin * 2
        spacing: Theme.spacing.xs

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

    // Button grid
    Grid {
        id: grid
        objectName: "callControls"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header.bottom
        anchors.topMargin: Theme.spacing.xxxl * 2
        columns: 2
        columnSpacing: 48
        rowSpacing: 16
        visible: !root.keypadOpen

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
            icon: "media-playback-pause-symbolic"
            text: qsTr("hold")
            checked: Telephony.onHold
            enabled: Telephony.callState === "active" || Telephony.callState === "held"
            onClicked: Telephony.hold(!Telephony.onHold)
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
            columnSpacing: 20
            rowSpacing: 12
            Repeater {
                model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
                delegate: Item {
                    required property string modelData
                    width: 72
                    height: 72
                    Rectangle {
                        anchors.fill: parent
                        radius: 36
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
                            typed.text = (typed.text + parent.modelData).slice(-16)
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
            anchors.margins: -12
            onClicked: root.keypadOpen = false
        }
    }

    Rectangle {
        id: endButton
        objectName: "endCallButton"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom + 36
        width: 72
        height: 72
        radius: 36
        color: Theme.red
        scale: endArea.pressed ? 0.92 : 1.0
        Behavior on scale { SpringBehavior { preset: Motion.snappy } }
        Icon {
            anchors.centerIn: parent
            name: "call-stop-symbolic"
            size: Theme.iconSize.medium
            color: "#FFFFFF"
        }
        MouseArea {
            id: endArea
            anchors.fill: parent
            anchors.margins: -8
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
