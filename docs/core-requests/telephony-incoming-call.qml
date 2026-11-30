// Reference integration for the call layer (see telephony.md).
// Not compiled by the build: copy the marked parts into shell/Main.qml.
//
// Layer order, low to high:  ... 40 lockscreen, 50 notificationcenter,
//                            55 call (NEW), 60 statusbar, ...
import QtQuick
import Tessera.Core
import Tessera.Services

Item {
    // 1. The slot. CallOverlay is invisible and does not take touches while idle,
    //    swallows them while a call exists, and springs in/out by itself.
    ShellSlot { name: "call"; z: 55; sourceComponent: Component { CallOverlay {} } }

    // 2. Keep the screen awake and the phone out of auto-lock during a call
    //    (until ShellState.callActive exists):
    readonly property bool callActive: Telephony.callState !== "idle"
    // e.g. in the power/auto-lock logic: if (callActive) restartIdleTimer()

    // 3. Optional: the power key declines a ringing call instead of locking.
    Connections {
        target: HardwareKeys
        // function onPowerPressed() { if (Telephony.callState === "ringing") Telephony.hangup() }
    }

    // 4. Try it without a modem (TESSERA_MOCK=1, or tessera-shot --component this file):
    Component.onCompleted: if (Session.mock)
        Telephony.simulateIncomingCall("+49 151 2345 6789", "Maya Okafor")
}
