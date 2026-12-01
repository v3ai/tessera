// CallStyle - sizes and colours of the call UI that Theme has no token for (yet).
// Local to Tessera.Services; see docs/core-requests/services.md ("call tokens").
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // Glyphs on a saturated disc (green answer, red end/decline): white in both appearances,
    // like Theme.tileGlyphOff but named for what it is.
    readonly property color glyphOnTint: Theme.tileGlyphOff
    readonly property real buttonSize: 76        // round call buttons (speaker, mute, ... End)
    readonly property real keySize: 78           // DTMF key, same as the dialer
    readonly property real avatarSize: 120       // incoming call
    readonly property real avatarGlyph: 56
    readonly property real pillHeight: 56        // call-waiting choices
    readonly property real sliderHeight: 72
    readonly property real captionGap: 8         // label below a call button
    readonly property real gridColumnSpacing: 48
    readonly property real gridRowSpacing: Theme.spacing.l
    readonly property real keypadColumnSpacing: Theme.spacing.xl
    readonly property real keypadRowSpacing: Theme.spacing.m
    readonly property real captionHeight: 24
    readonly property int maxTyped: 16

    // In-call screen (apps-comm spec 3.7)
    readonly property real columnPitch: 106      // column centres at W/2 - 106, W/2, W/2 + 106
    readonly property real rowPitch: 112         // row 1 centre above row 2 centre
    readonly property real bottomRowInset: 21 + 92   // row 2 centre at H - this
    readonly property real keyRowPitch: 92       // in-call keypad rows
    readonly property real inCallAvatar: 96
    readonly property real inCallAvatarTop: 56
    readonly property real inCallGlyph: 30
    readonly property real collapseSize: 44
    readonly property real collapseGlyph: 20
    readonly property real nameMinPixelSize: 22
    readonly property real nameKeypadY: 40
    readonly property int endedHoldMs: 1200      // "Call Ended" stays this long
    readonly property int statusFadeMs: 150
    readonly property color buttonRest: Qt.rgba(1, 1, 1, 0.18)
    readonly property color buttonRestPressed: Qt.rgba(1, 1, 1, 0.30)
    readonly property color buttonSelected: Qt.rgba(1, 1, 1, 1)
    readonly property color buttonSelectedPressed: Qt.rgba(1, 1, 1, 0.85)
    readonly property color glyphSelected: "#1C1C1E"
    readonly property color statusText: Qt.rgba(1, 1, 1, 0.70)
    readonly property real disabledOpacity: 0.35
    // Background: indigo -> blue, both darkened (no contact photos yet).
    readonly property color backgroundTop: Qt.darker(Theme.indigo, 2.2)
    readonly property color backgroundBottom: Qt.darker(Theme.blue, 3.4)
}
