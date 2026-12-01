// CallOverlay - the shell layer for phone calls. One instance fills the screen and
// sits ABOVE the lock screen (see docs/core-requests/services.md for the slot):
//
//   ShellSlot { name: "call"; z: 55; sourceComponent: Component { CallOverlay {} } }
//
// Idle: invisible and transparent to touches. Ringing: IncomingCall (slide to answer,
// Decline). Dialing / active / held: InCallScreen. It writes no ShellState; the shell
// reads `CallOverlay.shown` (or Telephony.callState) to e.g. keep the screen on.
import QtQuick
import Tessera.Core

Item {
    id: root
    objectName: "callOverlay"

    // A parked call screen (minimised to the status bar pill) leaves the screen to the rest of the shell.
    readonly property bool shown: Telephony.callState !== "idle" && !Telephony.callScreenParked
    readonly property bool ringing: Telephony.callState === "ringing"
    // 0..1, springs in/out.
    readonly property real presence: present.value

    visible: presence > 0.001
    opacity: Motion.clamp(presence, 0, 1)
    scale: Motion.mix(1.06, 1.0, Motion.clamp(presence, 0, 1))

    SpringValue {
        id: present
        preset: Motion.smooth
    }
    onShownChanged: present.animateTo(shown ? 1 : 0)

    Material {
        anchors.fill: parent
        kind: "overlay"
    }
    Rectangle {
        anchors.fill: parent
        color: Theme.dimmer
    }

    // Swallow touches so nothing underneath (lock screen, home) reacts during a call.
    MouseArea {
        anchors.fill: parent
        enabled: root.shown
        hoverEnabled: false
        onPressed: mouse => mouse.accepted = true
    }

    // The two screens never overlap: ringing fades out (and shrinks a little) first, the
    // in-call screen builds up behind it with its own staggered reveal. While the overlay
    // is not showing (presence 0) they jump, so a new call never ghosts the other screen.
    InCallScreen {
        id: inCall
        anchors.fill: parent
        opacity: root.shown && !root.ringing ? 1 : 0
        visible: opacity > 0.001
    }

    // Ringing screen presence: it appears at once with a new call (nothing under it to
    // blend with) and springs away when the call is answered or ends.
    SpringValue { id: ringShow; preset: Motion.snappy }
    onRingingChanged: {
        if (ringing)
            ringShow.snapTo(1)
        else
            ringShow.animateTo(0)
    }
    Component.onCompleted: { present.snapTo(shown ? 1 : 0); ringShow.snapTo(ringing ? 1 : 0) }

    IncomingCall {
        id: incoming
        anchors.fill: parent
        number: Telephony.currentNumber
        name: Telephony.currentName
        ringing: root.ringing
        opacity: ringShow.value
        scale: Motion.mix(0.94, 1.0, ringShow.value)
        visible: opacity > 0.001
        enabled: root.ringing
        onAccepted: Telephony.accept()
        onAcceptedEnding: Telephony.acceptWaiting(true)
        onDeclined: Telephony.hangup()
    }

    // Latched while it fades out, so the layout does not flip back to the slider.
    Binding {
        target: incoming
        property: "waiting"
        value: Telephony.callWaiting
        when: root.ringing
    }

    Connections {
        target: Telephony
        function onIncomingCall() { incoming.reset() }
        // The modem refused to answer: give the slider back.
        function onCallActionFailed(action) {
            if (action === "accept") {
                incoming.springBack()
                Haptics.notification(Haptics.Error)
            }
        }
    }
}
