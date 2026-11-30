// ShellText — Text with the shell typography defaults (Inter, body style, label colour).
//   ShellText { text: "Wi-Fi"; font: Theme.headline; color: Theme.onWallpaper }
import QtQuick

Text {
    font: Theme.body
    color: Theme.label
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
