// KbStyle - keyboard colour and type tokens (docs/specs/keyboard.md 2.2, 2.3).
// Local until core adds Theme.keyboard.* (docs/core-requests/keyboard.md).
// `dark` is driven by Keyboard (ShellState.darkMode or Keyboard.forceDark).
pragma Singleton
import QtQuick
import Tessera.Core

QtObject {
    id: style

    property bool dark: ShellState.darkMode

    // ---- panel
    readonly property color panelTint: dark ? Qt.rgba(0x17 / 255, 0x17 / 255, 0x17 / 255, 0.86) : Qt.rgba(0xE3 / 255, 0xE5 / 255, 0xE9 / 255, 0.86)
    // Drawn instead of the blur while the panel moves: the tint, a little denser.
    readonly property color panelFlatTint: dark ? Qt.rgba(0x17 / 255, 0x17 / 255, 0x17 / 255, 0.94) : Qt.rgba(0xE3 / 255, 0xE5 / 255, 0xE9 / 255, 0.94)
    readonly property color panelFallback: dark ? "#171717" : "#E3E5E9"
    readonly property real panelRadius: 26
    // Without the predictive bar the first key row starts 6 pt below the panel's top edge
    // and 3 pt from its sides: under a 26 pt corner the caps of the outer keys (q, p, 1, 3)
    // stood out over the panel's rounded corners. A tighter corner keeps them inside with
    // the same 3 pt of panel around them.
    readonly property real panelRadiusCompact: 12

    // ---- keys
    readonly property color keyFill: dark ? "#404040" : "#FFFFFF"
    readonly property color keyFillPressed: dark ? "#6A6A6A" : "#C9CCD2"
    readonly property color keyLabel: dark ? "#FFFFFF" : "#000000"
    readonly property color actionFill: Theme.accent
    readonly property color actionLabel: "#FFFFFF"
    readonly property color disabledLabel: Theme.tertiaryLabel
    readonly property real keyRadius: 7
    readonly property real padKeyRadius: 8
    readonly property color contrastBorder: Theme.separator

    // ---- predictive bar
    readonly property color separator: dark ? "#2E2E2E" : "#D9DBDF"
    readonly property real separatorHeight: 16
    readonly property color candidateText: Theme.label
    readonly property color candidateTyped: Theme.secondaryLabel
    readonly property real candidateHighlightRadius: 8
    readonly property real candidateHighlightInset: 4

    // ---- bottom strip
    readonly property color stripGlyph: Qt.rgba(keyLabel.r, keyLabel.g, keyLabel.b, 0.75)
    readonly property real stripButton: 40
    readonly property real stripGlyphSize: 26
    readonly property real stripButtonCenterX: 42
    readonly property real stripButtonCenterY: 22
    // Dictation (microphone button): filled accent circle while listening, dimmed when unavailable.
    readonly property color micListeningFill: actionFill
    readonly property color micListeningGlyph: actionLabel
    readonly property real micUnavailableOpacity: 0.45
    readonly property real dictationHintSize: 15

    // ---- pop-ups
    readonly property color popupShadow: dark ? Qt.rgba(0, 0, 0, 0.5) : Qt.rgba(0, 0, 0, 0.22)
    readonly property real popupShadowY: 2
    readonly property real popupShadowBlur: 10
    readonly property real previewHeadHeight: 54
    readonly property real previewNeck: 10
    readonly property real previewHeadRadius: 10
    readonly property real previewNeckRadius: 8
    readonly property real previewEdgeMargin: 2
    // Preview balloons kept built (KeyboardView): centred, left edge, right edge, wide key.
    readonly property int previewBalloons: 4
    readonly property color alternatesHighlight: Theme.accent
    readonly property color alternatesHighlightLabel: "#FFFFFF"
    readonly property real alternatesRadius: 10
    readonly property real alternatesCellRadius: 7

    // ---- text (fixed metrics: key labels do not follow Theme.textScale)
    readonly property int labelWeight: Theme.boldText ? Font.Medium : Font.Normal
    readonly property real letterSize: 22
    readonly property real functionSize: 16
    readonly property real padDigitSize: 26
    readonly property real padLettersSize: 10
    readonly property real padLettersSpacing: 2
    readonly property real previewSize: 34
    readonly property real alternatesSize: 26
    readonly property real candidateSize: 16
    readonly property real candidateMinScale: 0.8

    // ---- trackpad / emoji
    readonly property real emojiSize: 32
    readonly property real emojiCellWidth: 44
    readonly property real emojiCellHeight: 40
    readonly property real emojiHeadingSize: 12
    readonly property real emojiHeadingHeight: 20
    readonly property real emojiCategoryBar: 36
    readonly property real emojiCategoryGlyph: 20
    readonly property color emojiPressed: Theme.fill
    readonly property color emojiCategoryCurrent: Theme.fill
}
