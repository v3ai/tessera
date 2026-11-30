// IncomingCall - full-screen ringing call: caller, Decline, and slide-to-answer.
//
// Pure view: `CallOverlay` binds it to Telephony. Signals: accepted(), declined().
// While `ringing` it taps a repeating haptic pattern.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "incomingCall"

    property string number
    property string name
    property bool ringing: true
    readonly property string caller: name.length > 0 ? name : (number.length > 0 ? number : qsTr("Unknown caller"))
    readonly property string subtitle: name.length > 0 ? number : qsTr("mobile")

    signal accepted()
    signal declined()

    // Spring the slider back and re-arm it (next call).
    function reset() { slider.reset() }

    Column {
        id: header
        objectName: "callHeader"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.safeArea.top + 56
        width: parent.width - 2 * Theme.margin * 2
        spacing: Theme.spacing.xs

        ShellText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("incoming call")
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
        width: 120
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
            size: 56
            color: Theme.onWallpaperSecondary
        }
    }

    // Decline: a round red button with its caption.
    Item {
        id: decline
        objectName: "declineButton"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: slider.top
        anchors.bottomMargin: Theme.spacing.xxxl
        width: 76
        height: 76 + 24

        Rectangle {
            id: declineDisc
            width: 68
            height: 68
            radius: 34
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.red
            scale: declineArea.pressed ? 0.92 : 1.0
            opacity: declineArea.pressed ? 0.8 : 1.0
            Behavior on scale { SpringBehavior { preset: Motion.snappy } }
            Icon {
                anchors.centerIn: parent
                name: "call-stop-symbolic"
                size: Theme.iconSize.medium
                color: "#FFFFFF"
            }
        }
        ShellText {
            anchors.top: declineDisc.bottom
            anchors.topMargin: Theme.spacing.xs
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Decline")
            font: Theme.footnote
            color: Theme.onWallpaper
        }
        MouseArea {
            id: declineArea
            objectName: "declineArea"
            anchors.fill: parent
            anchors.margins: -8
            onClicked: {
                Haptics.notification(Haptics.Warning)
                root.declined()
            }
        }
    }

    SlideToAnswer {
        id: slider
        objectName: "slideToAnswer"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.safeArea.bottom + 36
        width: parent.width - 2 * Theme.margin * 2
        text: qsTr("slide to answer")
        onCommitted: {
            Haptics.notification(Haptics.Success)
            root.accepted()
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
