// KitText - Text with the Kit typography defaults (Inter, body style, label colour).
//   KitText { text: "Wi-Fi"; font: KitTheme.headline; color: KitTheme.secondaryLabel }
import QtQuick

Text {
    font: KitTheme.body
    color: KitTheme.label
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
