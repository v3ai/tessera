import QtQuick
import Tessera.Kit
import "Glyphs.js" as Glyphs

// One search result: glyph tile, title with the matching characters in semibold, the panel it
// lives in as subtitle, chevron. Laid out like an SRow so search and the root list line up.
//   ResultRow { title: "Brightness"; query: "bri"; subtitle: "Display & Brightness"; glyph: "display" }
Item {
    id: row
    property string title
    property string subtitle
    property string query
    property string glyph
    property color tint: KitTheme.blue
    property bool isLast: false             // set by ListSection
    property bool isFirst: false
    property real cornerRadius: 0
    signal clicked()

    width: parent ? parent.width : 320
    implicitHeight: Math.max(KitTheme.rowHeight, textCol.implicitHeight + 2 * 11)
    height: implicitHeight

    Accessible.role: Accessible.Button
    Accessible.name: title + (subtitle !== "" ? ", " + subtitle : "")

    function plain(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    // "Display & Brightness" + "bri" -> "Display &amp; <span style=...600>Bri</span>ghtness" (first match,
    // case-insensitive). Semibold (600), not bold: StyledText only knows <b>, so this is rich text.
    function marked(text, q) {
        const at = q === "" ? -1 : text.toLowerCase().indexOf(q.toLowerCase())
        if (at < 0)
            return plain(text)
        return plain(text.slice(0, at)) + "<span style=\"font-weight:600\">" + plain(text.slice(at, at + q.length)) + "</span>" + plain(text.slice(at + q.length))
    }

    Rectangle {
        anchors.fill: parent
        topLeftRadius: row.isFirst ? row.cornerRadius : 0
        topRightRadius: row.isFirst ? row.cornerRadius : 0
        bottomLeftRadius: row.isLast ? row.cornerRadius : 0
        bottomRightRadius: row.isLast ? row.cornerRadius : 0
        color: KitTheme.pressedFill
        opacity: area.pressed ? 1 : 0
    }
    Rectangle {
        id: tile
        x: KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        width: KitTheme.iconTile
        height: KitTheme.iconTile
        radius: 7
        color: row.tint
        Accessible.ignored: true
        KitIcon {
            anchors.centerIn: parent
            path: Glyphs.path(row.glyph)
            size: 18
            strokeWidth: 1.9
            color: "#FFFFFF"
        }
    }
    readonly property real textLeft: tile.x + tile.width + KitTheme.spacing.m
    Column {
        id: textCol
        x: row.textLeft
        anchors.verticalCenter: parent.verticalCenter
        width: chevron.x - x - KitTheme.spacing.s
        spacing: 1
        KitText {
            objectName: "resultTitle"
            width: parent.width
            textFormat: row.query !== "" ? Text.RichText : Text.PlainText
            text: row.query !== "" ? row.marked(row.title, row.query) : row.title
        }
        KitText {
            objectName: "rowSubtitle"
            width: parent.width
            visible: row.subtitle !== ""
            text: row.subtitle
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
    }
    KitIcon {
        id: chevron
        x: row.width - width - KitTheme.margin
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-right"
        size: 16
        strokeWidth: 2.6
        color: KitTheme.tertiaryLabel
    }
    Rectangle {
        visible: !row.isLast
        anchors.bottom: parent.bottom
        x: row.textLeft
        width: parent.width - x
        height: KitTheme.hairline
        color: KitTheme.separator
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: row.clicked()
    }
}
