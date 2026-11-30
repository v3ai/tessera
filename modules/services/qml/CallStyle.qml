// CallStyle - sizes and colours of the call UI that Theme has no token for (yet).
// Local to Tessera.Services; see docs/core-requests/services.md ("call tokens").
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // Glyphs on a saturated disc (green answer, red end/decline): white in both appearances,
    // like Theme.tileGlyphOff but named for what it is.
    readonly property color glyphOnTint: Theme.tileGlyphOff
    readonly property real buttonSize: 72        // round call buttons (mute, keypad, ... End)
    readonly property real keySize: 72           // DTMF key
    readonly property real avatarSize: 120
    readonly property real avatarGlyph: 56
    readonly property real pillHeight: 56        // call-waiting choices
    readonly property real sliderHeight: 72
    readonly property real captionGap: Theme.spacing.xs
    readonly property real gridColumnSpacing: 48
    readonly property real gridRowSpacing: Theme.spacing.l
    readonly property real keypadColumnSpacing: Theme.spacing.xl
    readonly property real keypadRowSpacing: Theme.spacing.m
    readonly property real captionHeight: 24
    readonly property int maxTyped: 16
}
