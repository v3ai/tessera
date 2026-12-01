// CCStyle - Control Center sizes, colours and spring presets Theme / Motion have
// no token for (overlays spec 4.4 - 4.6). See docs/core-requests/controlcenter.md.
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    // Press hint (cc.press) and slider release (slider.release) presets.
    readonly property var pressPreset: ({ response: 0.25, dampingFraction: 0.75 })
    readonly property var releasePreset: ({ response: 0.30, dampingFraction: 0.60 })
    readonly property real pressScale: 1.04
    readonly property real longPressSeconds: 0.4

    // Sliders
    readonly property real sliderGlyph: 26
    readonly property real sliderGlyphBottom: 18      // glyph centre this far above the bottom + half its size
    readonly property real sliderStretch: 0.12        // max over-drag stretch (x length)
    readonly property real sliderStretchLength: 152   // rubber band dimension (collapsed slider height)
    readonly property color coveredGlyph: "#4D4D52"   // glyph under the white fill
    readonly property color hairline: Qt.rgba(1, 1, 1, 0.14)

    // Expanded slider platter
    readonly property real platterWidth: 320
    readonly property real platterHeight: 440
    readonly property real tallSliderWidth: 112
    readonly property real tallSliderHeight: 300
    readonly property real tallSliderRadius: 36
    readonly property real toggleSize: 56
    readonly property real outputRowHeight: 44

    // CC status row and chrome row (spec 4.3)
    readonly property real statusRowHeight: 44
    readonly property real statusRowInset: 24
    readonly property real statusRowGap: 6
    readonly property real statusGlyph: 14
    readonly property real chromeRowY: 52
    readonly property real chromeButton: 32

    // Media module collapsed (spec 4.7)
    readonly property real mediaPadding: 16
    readonly property real mediaArt: 48
    readonly property real mediaArtRadius: 10
    readonly property real mediaTextGap: 8
    readonly property real mediaSkipGlyph: 22
    readonly property real mediaPlayGlyph: 28
    readonly property real mediaTransportHit: 44
    readonly property real mediaTransportBottom: 18   // glyph bottom above the module bottom
    readonly property real mediaInertOpacity: 0.3
    readonly property real marqueeFade: 8
    readonly property int marqueePauseMs: 1500

    // Opening choreography (spec 4.2)
    readonly property real rowStagger: 0.05     // per row of p
    readonly property real rowScaleFrom: 0.86
    readonly property real rowRise: 36          // pt a row starts above its place
    readonly property real overshootScale: 0.08 // per unit of p beyond 1
    readonly property real expandHintScale: 1.06  // expandable modules lean toward their platter
    readonly property real hintCancelDistance: 10
}
