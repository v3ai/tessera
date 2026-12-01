// GlassCard - a translucent rounded card over the sky, with a small glyph + caption header.
//   GlassCard { title: "Hourly forecast"; glyph: Glyphs.clock; Item { ... } }
//
// Card stacking: `stickY` is the line (in this card's coordinates) under the location's pinned
// header. Nothing of the card is drawn above it; once the card's top passes it, the header row
// sticks to the line while the body keeps sliding up beneath it (clipped at the header's bottom
// edge) and the background shrinks with it. When the body is gone the header is pushed away.
//
// Glyphs inside cards use Glyph (not KitIcon) so they are clipped on the software renderer too.
import QtQuick
import Tessera.Kit
import "Sky.js" as Sky

Item {
    id: card
    property string title
    property string glyph                       // 24 x 24 SVG path (Glyphs.js)
    property real bottomPadding: 12
    property color fill: Sky.cardFill("cloudy", 1, false)
    property real stickY: -1e9                  // pinned header line, card coordinates
    property bool tappable: false
    property bool fixedHeight: false            // tiles: the body fills the card (children may use parent.height)
    default property alias content: body.data
    readonly property real headerHeight: title !== "" ? 34 : 0
    readonly property real bodyHeight: height - headerHeight    // for fixed-height tiles
    // Where the header row is drawn and how much of the top is cut away.
    readonly property real headerY: Math.max(0, Math.min(height - headerHeight, stickY))
    readonly property real clipTop: Math.max(0, Math.min(height, stickY))
    readonly property bool stuck: stickY > 0
    // Scrolled completely under the header. (Never toggles `visible`: the card must keep its
    // slot in the column, or the cards below would jump up.)
    readonly property bool covered: clipTop >= height
    readonly property real visibleBodyHeight: Math.max(0, height - headerY - headerHeight)
    signal clicked()

    implicitHeight: headerHeight + body.childrenRect.height + bottomPadding
    width: parent ? parent.width : 361

    // Below the content, so the hourly strip still flicks sideways; taps elsewhere open the details.
    MouseArea {
        anchors.fill: parent
        anchors.topMargin: card.clipTop
        enabled: card.tappable
        onClicked: card.clicked()
        onDoubleClicked: card.clicked()
    }

    Item {
        id: viewport
        y: card.clipTop
        width: card.width
        height: card.height - card.clipTop
        clip: true

        Item {
            id: inner
            y: -card.clipTop
            width: card.width
            height: card.height

            Rectangle {
                objectName: "cardBackground"
                y: card.headerY
                width: parent.width
                height: card.height - card.headerY
                radius: Sky.cardRadius
                color: card.fill
                border.width: KitTheme.hairline
                border.color: Sky.hairline
            }
            Item {
                id: bodyClip
                y: card.headerY + card.headerHeight
                width: parent.width
                height: Math.max(0, card.height - y)
                clip: true
                Item {
                    id: body
                    y: card.headerHeight - bodyClip.y
                    width: card.width
                    height: card.fixedHeight ? card.bodyHeight : childrenRect.height
                }
            }
            Row {
                objectName: "cardHeader"
                visible: card.title !== ""
                x: 16
                y: card.headerY
                height: card.headerHeight
                spacing: 6
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: card.glyph !== ""
                    path: card.glyph
                    size: 13
                    strokeWidth: 2.2
                    color: Sky.inkSecondary
                }
                KitText {
                    objectName: "cardTitle"
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.title.toUpperCase()
                    font.family: KitTheme.fontFamily
                    font.pixelSize: KitTheme.footnote.pixelSize
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.3
                    color: Sky.inkSecondary
                }
            }
        }
    }
}
