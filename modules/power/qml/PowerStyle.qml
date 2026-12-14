// PowerStyle - sizes, colours and timings of the power sheet that Theme / Motion
// have no token for (overlays spec 8.2 - 8.4). See docs/core-requests/power.md.
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    readonly property real sideInset: 48
    readonly property real trackHeight: 72
    readonly property real trackTopGap: 32          // below the status bar height
    readonly property real knobGlyph: 30
    readonly property real buttonHeight: 52          // Restart
    readonly property real buttonGap: 16
    readonly property real emergencyTop: 0.62        // of the screen height
    readonly property real cancelSize: 64
    readonly property real cancelBottomInset: 56     // circle bottom at H - this
    readonly property real cancelLabelGap: 8
    readonly property real cancelGlyph: 22           // length of a stroke of the cross
    readonly property real cancelStroke: 2.5
    readonly property real spinnerSize: 28
    readonly property color glass: Qt.rgba(1, 1, 1, 0.16)
    readonly property color glassPressed: Qt.rgba(1, 1, 1, 0.28)
    readonly property color veil: Qt.rgba(0, 0, 0, 0.45)
    readonly property color black: "#000000"
    readonly property real labelBaseOpacity: 0.5
    readonly property real shimmerWidth: 112
    readonly property int shimmerSteps: 14           // strips that make the band's soft edges
    readonly property int shimmerPeriodMs: 2400
    readonly property real slideFadeEnd: 0.6         // of the knob's travel: the other controls are gone
    readonly property real slideDarken: 0.6          // black over the backdrop at the end of the travel
    readonly property int fadeOutMs: 250             // the other controls after a commit
    readonly property int blackoutMs: 500            // screen to black before power off
    readonly property int staggerMs: 40
    readonly property real dropDistance: 40          // power slider drops in from above
    readonly property real riseDistance: 20          // the rest rises
    readonly property int idleTimeoutMs: 60000
}
