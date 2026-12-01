import QtQuick
import Tessera.Kit

// Grey explanation text between list sections.
//   mode "plain":  a paragraph (inside sheets, under controls)
//   mode "header": looks like a ListSection header (upper case), goes above its section
//   mode "footer": looks like a ListSection footer, tucked up under the section before it
//
// Why not ListSection.header / footer? A ListSection that starts out invisible, or whose footer
// text changes while shown, trips a binding loop in the Kit's header/footer text. Sections that
// come and go (Wi-Fi networks, paired devices, passcode on/off) therefore carry no header or
// footer of their own and use these. See docs/core-requests/kit-settings.md.
Item {
    id: hint
    property string text
    property string mode: "plain"
    property alias font: label.font
    property alias color: label.color

    readonly property real _tuck: mode === "footer" ? KitTheme.spacing.xxl - KitTheme.spacing.s : 0
    readonly property real _side: mode === "plain" ? KitTheme.margin : KitTheme.margin + KitTheme.spacing.l

    width: parent ? parent.width : 320
    height: text === "" ? 0 : label.y + label.implicitHeight + (mode === "header" ? KitTheme.spacing.s - 2 : (mode === "footer" ? KitTheme.spacing.xxl : KitTheme.spacing.m))
    visible: text !== ""

    KitText {
        id: label
        x: hint._side
        y: hint.mode === "plain" ? KitTheme.spacing.s : -hint._tuck
        width: hint.width - hint._side - KitTheme.margin
        text: hint.text
        font.family: KitTheme.fontFamily
        font.pixelSize: KitTheme.footnote.pixelSize
        font.letterSpacing: -0.1
        color: KitTheme.secondaryLabel
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        font.capitalization: hint.mode === "header" ? Font.AllUppercase : Font.MixedCase
    }
}
