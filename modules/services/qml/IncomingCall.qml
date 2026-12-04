// IncomingCall - full-screen ringing call: caller, Decline, and slide-to-answer.
// While another call is live (`waiting`) the slider is replaced by the choices the
// network offers: Hold & Accept, End & Accept, Decline.
//
// Pure view: `CallOverlay` binds it to Telephony. Signals: accepted() (waiting: hold the
// live call), acceptedEnding() (waiting: end the live call), declined().
// While `ringing` it taps a repeating haptic pattern.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "incomingCall"

    property string number
    property string name
    property bool ringing: true
    property bool waiting: false
    readonly property string caller: name.length > 0 ? name : (number.length > 0 ? number : qsTr("Unknown caller"))
    // The number under a known name; nothing is invented for a bare number.
    readonly property string subtitle: name.length > 0 ? number : ""

    signal accepted()
    signal acceptedEnding()
    signal declined()

    // Spring the slider back and re-arm it (next call, or the modem refused the answer).
    function reset(): void { slider.reset() }
    // Visible, animated variant for a refused answer.
    function springBack(): void { slider.springBack() }

    Column {
        id: header
        objectName: "callHeader"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.safeArea.top + Theme.spacing.xxxl + Theme.spacing.xxl
        width: parent.width - 2 * Theme.margin * 2
        spacing: Theme.spacing.xs

        ShellText {
            objectName: "callKind"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.waiting ? qsTr("call waiting") : qsTr("incoming call")
            font: Theme.callout
            color: Theme.onWallpaperSecondary
        }
        ShellText {
            objectName: "callerName"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.caller
            font: Theme.largeTitle
            color: Theme.onWallpaper
            elide: Text.ElideMiddle
        }
        ShellText {
            objectName: "callerSubtitle"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.subtitle
            font: Theme.title3
            color: Theme.onWallpaperSecondary
            visible: text.length > 0
        }
    }

    // Avatar placeholder: initial or generic glyph on a soft disc.
    Rectangle {
        objectName: "callAvatar"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header.bottom
        anchors.topMargin: Theme.spacing.xxxl
        width: CallStyle.avatarSize
        height: width
        radius: width / 2
        color: Theme.tileOff
        ShellText {
            anchors.centerIn: parent
            visible: root.name.length > 0
            text: root.name.length > 0 ? root.name.charAt(0).toUpperCase() : ""
            font: Theme.largeTitle
            color: Theme.onWallpaper
        }
        Icon {
            anchors.centerIn: parent
            visible: root.name.length === 0
            name: "avatar-default-symbolic"
            size: CallStyle.avatarGlyph
            color: Theme.onWallpaperSecondary
        }
    }

    // Decline: a round red button with its caption (single incoming call).
    Item {
        id: decline
        objectName: "declineButton"
        visible: !root.waiting
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: slider.top
        anchors.bottomMargin: Theme.spacing.xxxl
        width: CallStyle.buttonSize + Theme.spacing.s
        height: CallStyle.buttonSize + Theme.spacing.s + CallStyle.captionHeight

        Rectangle {
            id: declineDisc
            width: CallStyle.buttonSize
            height: width
            radius: width / 2
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.red
            scale: declineArea.pressed ? 0.92 : 1.0
            opacity: declineArea.pressed ? 0.8 : 1.0
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
            Icon {
                anchors.centerIn: parent
                name: "call-stop-symbolic"
                size: Theme.iconSize.medium
                color: CallStyle.glyphOnTint
            }
        }
        ShellText {
            anchors.top: declineDisc.bottom
            anchors.topMargin: CallStyle.captionGap
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Decline")
            font: Theme.footnote
            color: Theme.onWallpaper
        }
        MouseArea {
            id: declineArea
            objectName: "declineArea"
            anchors.fill: parent
            anchors.margins: -Theme.spacing.s
            onClicked: {
                Haptics.notification(Haptics.Warning)
                root.declined()
            }
        }
    }

    SlideToAnswer {
        id: slider
        objectName: "slideToAnswer"
        visible: !root.waiting
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom + Theme.spacing.xxxl + Theme.spacing.xs
        width: parent.width - 2 * Theme.margin * 2
        text: qsTr("slide to answer")
        onCommitted: {
            Haptics.notification(Haptics.Success)
            root.accepted()
        }
    }

    // Call waiting: the three things the network lets you do.
    Column {
        id: choices
        objectName: "waitingChoices"
        visible: root.waiting
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom + Theme.spacing.xxxl + Theme.spacing.xs
        width: parent.width - 2 * Theme.margin * 2
        spacing: Theme.spacing.m

        Repeater {
            model: [
                { name: "holdAndAcceptButton", label: qsTr("Hold & Accept"), color: Theme.green, action: 0 },
                { name: "endAndAcceptButton", label: qsTr("End & Accept"), color: Theme.green, action: 1 },
                { name: "waitingDeclineButton", label: qsTr("Decline"), color: Theme.red, action: 2 }
            ]
            delegate: Rectangle {
                id: pill
                required property var modelData
                objectName: modelData.name
                width: parent.width
                height: CallStyle.pillHeight
                radius: height / 2
                color: modelData.color
                scale: pillArea.pressed ? 0.97 : 1.0
                opacity: pillArea.pressed ? 0.85 : 1.0
                Behavior on scale { SpringBehavior { preset: Motion.snappy } }
                ShellText {
                    anchors.centerIn: parent
                    text: pill.modelData.label
                    font: Theme.headline
                    color: CallStyle.glyphOnTint
                }
                MouseArea {
                    id: pillArea
                    anchors.fill: parent
                    onClicked: {
                        if (pill.modelData.action === 2) {
                            Haptics.notification(Haptics.Warning)
                            root.declined()
                        } else {
                            Haptics.notification(Haptics.Success)
                            if (pill.modelData.action === 0)
                                root.accepted()
                            else
                                root.acceptedEnding()
                        }
                    }
                }
            }
        }
    }

    // Ring pattern: a double tap every 1.6 s while it rings.
    Timer {
        id: ring
        objectName: "ringTimer"
        interval: 1600
        repeat: true
        running: root.ringing && root.visible
        triggeredOnStart: true
        onTriggered: {
            Haptics.impact(Haptics.Heavy)
            pause.restart()
        }
    }
    Timer {
        id: pause
        interval: 180
        onTriggered: Haptics.impact(Haptics.Medium)
    }
}
