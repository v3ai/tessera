// VeraTokens: every size, time and colour of Vera's layer in one place. Derived from Theme and Motion
// where core has the concept; the rest are local until core grows tokens for them
// (docs/core-requests/voice.md).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // ---- geometry (pt)
    readonly property real orbSize: 120                       // the orb's box; it is also the mic button
    readonly property real orbCore: 60                        // the core disc at full size
    readonly property real micTarget: Math.max(orbSize * 0.7, Theme.minTouchTarget)
    readonly property real sideMargin: Theme.margin
    readonly property real orbBottomGap: Theme.homeIndicatorHeight + Theme.spacing.s
    readonly property real edgeStrip: 24                      // bottom strip left to the home gesture
    readonly property real swipeDismiss: 56                   // downward travel that closes the overlay
    readonly property real cardOverlap: -Theme.spacing.m      // the card sits this far into the orb's box
    readonly property real slideDistance: 36                  // the stack rises this far while appearing
    readonly property real buttonHeight: Theme.minTouchTarget

    // ---- colour
    readonly property color scrim: Qt.rgba(0, 0, 0, 0.38)

    // ---- time (ms)
    readonly property int thinkMs: Motion.normal             // shortest "thinking" beat (0 with instant animations)
    readonly property int dwellMs: 6000                       // an answer stays this long, then the overlay closes
    readonly property int listenWatchdogMs: 12000             // no result this long after listening began: error card
    readonly property int unlockResumeMs: 30000               // an unlock this soon after tapping Unlock resumes the request
    readonly property int ringHapticMs: 1400                  // pulse of a ringing timer or alarm
    readonly property int ringCapMs: 300000                   // 5 min of ringing, then a "missed" notification
    readonly property int snoozeSeconds: 540                  // 9 min, as the Clock app
}
