// KitText - Text with the Kit typography defaults (Inter, body style, label colour).
//   KitText { text: "Wi-Fi"; textStyle: "headline"; color: KitTheme.secondaryLabel }
//   KitText { text: "Done"; textStyle: "body"; emphasized: true }
// `textStyle` picks a style of the type ramp (largeTitle, title1..3, headline, body, callout,
// subheadline, footnote, caption1, caption2); size, weight, tracking and the fixed line pitch
// (leading) follow the text-size setting and Bold Text.
// Setting `font` directly still works (legacy callers): the text then keeps the font's natural
// line pitch, so existing layouts do not move. New code uses textStyle.
import QtQuick

Text {
    id: t
    property string textStyle: "body"
    property bool emphasized: false
    readonly property var _style: KitTheme.textStyle(textStyle, { emphasized: emphasized })
    // True while `font` is the style's font (not replaced by a caller).
    readonly property bool _styled: font.pixelSize === _style.font.pixelSize && font.weight === _style.font.weight
                                    && font.family === _style.font.family
    readonly property real leading: _styled ? _style.leading : -1

    font: _style.font
    color: KitTheme.label
    elide: Text.ElideRight
    textFormat: Text.PlainText
    // Fixed line pitch per style (foundations spec 3.5). A caller that sets a proportional
    // `lineHeight` (a factor like 1.3; pixel leadings are >= 11) gets proportional spacing.
    lineHeightMode: t.leading > 0 && t.lineHeight >= 4 ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: t.leading > 0 ? t.leading : 1.0
}
