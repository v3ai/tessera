// CallOverlay - the shell layer for phone calls. One instance fills the screen and
// sits ABOVE the lock screen (see docs/core-requests/telephony.md for the slot):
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

    readonly property bool shown: Telephony.callState !== "idle"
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
    Component.onCompleted: present.snapTo(shown ? 1 : 0)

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

    InCallScreen {
        anchors.fill: parent
        opacity: root.ringing ? 0 : 1
        visible: opacity > 0.001
        Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
    }

    IncomingCall {
        id: incoming
        anchors.fill: parent
        number: Telephony.currentNumber
        name: Telephony.currentName
        ringing: root.ringing
        opacity: root.ringing ? 1 : 0
        visible: opacity > 0.001
        enabled: root.ringing
        Behavior on opacity { SpringBehavior { preset: Motion.smooth } }
        onAccepted: Telephony.accept()
        onDeclined: Telephony.hangup()
    }

    Connections {
        target: Telephony
        function onIncomingCall() { incoming.reset() }
    }
}
