// ShellText — Text with the shell typography defaults (Inter, body style, label colour).
//   ShellText { text: "Wi-Fi"; textStyle: "headline"; color: Theme.onWallpaper }
// `textStyle` (+ `emphasized`) sets font and the style's fixed line pitch (Theme.leading.*), so the
// implicit height of one line is the style's leading. Setting `font` explicitly still works (legacy).
import QtQuick

Text {
    id: text
    property string textStyle: ""
    property bool emphasized: false
    readonly property var _style: textStyle.length > 0 ? Theme.textStyle(textStyle, { emphasized: emphasized }) : null

    font: _style ? _style.font : Theme.body
    lineHeightMode: _style ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: _style ? _style.leading : 1.0
    color: Theme.label
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
