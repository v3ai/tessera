// TabCard - one tab in the overview grid (spec 5.5): a thumbnail with the window's aspect ratio and a
// close button in its corner, the favicon and title on a strip below it. Drag it sideways to close
// it (it follows the finger and flies off past the threshold); long press for the card menu.
// Thumbnails need the GL renderer; with the software renderer a plate with the site's initial is drawn.
import QtQuick
import QtQuick.Effects
import Tessera.Kit
import "MockSite.js" as Mock

Item {
    id: card

    property Item tabItem: null              // the BrowserTab shown by this card
    property bool current: false
    property bool isPrivate: false
    property real thumbHeight: 200
    readonly property string host: tabItem ? tabItem.host : ""
    readonly property string title: tabItem ? tabItem.displayTitle : ""
    readonly property real dragX: drag.value
    readonly property alias thumbnail: thumb
    signal selected()
    signal closeRequested()
    signal longPressed(real x, real y)

    // Local tokens (spec 5.5, est.).
    readonly property real thumbRadius: 16
    readonly property real titleGap: 8
    readonly property real titleHeight: 18
    readonly property real closeSize: 24
    readonly property real closeInset: 8
    readonly property real outlineWidth: 3
    readonly property real closeFraction: 0.4      // of the card width
    readonly property real closeSpeed: 600         // pt/s

    readonly property bool _gl: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property var _palette: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink, KitTheme.teal, KitTheme.indigo, KitTheme.purple]
    readonly property color plateColor: host !== "" ? _palette[Mock.hash(host) % _palette.length] : KitTheme.gray

    function refresh() { if (thumbLoader.item) thumbLoader.item.refresh() }
    function close() {
        _closing = true
        drag.animateTo(-card.width * 1.4, -1200)
    }
    property bool _closing: false

    width: 172
    height: thumbHeight + titleGap + titleHeight

    KitSpring {
        id: drag
        preset: KitMotion.snappy
        onSettled: if (card._closing) { card._closing = false; card.closeRequested() }
    }

    Item {
        id: body
        width: parent.width
        height: parent.height
        x: drag.value
        opacity: 1 - KitMotion.clamp(Math.abs(drag.value) / (card.width * 1.1), 0, 1)
        scale: card._closing || drag.value !== 0 ? 1 - 0.06 * KitMotion.clamp(Math.abs(drag.value) / card.width, 0, 1) : 1

        // z 0 and declared first: with a negative z it would be hit-tested after body's DragHandler
        // and never see the tap.
        MouseArea {
            objectName: "tabCardTap"
            anchors.fill: parent
            onClicked: card.selected()
            onPressAndHold: (mouse) => card.longPressed(mouse.x, mouse.y)
        }

        // Current tab: an accent outline just outside the thumbnail.
        Rectangle {
            objectName: "tabCardOutline"
            visible: card.current
            x: thumb.x - card.outlineWidth - 1
            y: thumb.y - card.outlineWidth - 1
            width: thumb.width + 2 * (card.outlineWidth + 1)
            height: thumb.height + 2 * (card.outlineWidth + 1)
            radius: card.thumbRadius + card.outlineWidth + 1
            color: "transparent"
            border.width: card.outlineWidth
            border.color: KitTheme.accent
        }

        Item {
            id: thumb
            objectName: "tabCardThumb"
            width: parent.width
            height: card.thumbHeight

            // Software renderer (or no tab yet): an initial on a tinted plate.
            Rectangle {
                anchors.fill: parent
                radius: card.thumbRadius
                visible: !card._gl || card.tabItem === null
                border.width: KitTheme.hairline
                border.color: KitTheme.separator
                color: card.tabItem && card.tabItem.showsStart
                       ? (card.isPrivate ? Qt.darker(KitTheme.indigo, KitTheme.dark ? 4 : 2.6) : KitTheme.secondaryBackground)
                       : Qt.tint(KitTheme.background, Qt.rgba(card.plateColor.r, card.plateColor.g, card.plateColor.b, KitTheme.dark ? 0.35 : 0.2))
                KitIcon {
                    anchors.centerIn: parent
                    visible: card.host === ""
                    name: card.isPrivate ? "moon" : "star"
                    size: 34
                    color: card.isPrivate ? Qt.rgba(1, 1, 1, 0.7) : KitTheme.secondaryLabel
                }
                KitText {
                    anchors.centerIn: parent
                    visible: card.host !== ""
                    text: card.host.charAt(0).toUpperCase()
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 54
                    font.weight: Font.DemiBold
                    color: card.plateColor
                }
            }

            Loader {
                id: thumbLoader
                anchors.fill: parent
                active: card._gl && card.tabItem !== null
                sourceComponent: Item {
                    function refresh() { tex.scheduleUpdate() }
                    ShaderEffectSource {
                        id: tex
                        anchors.fill: parent
                        visible: false
                        sourceItem: card.tabItem
                        sourceRect: Qt.rect(0, 0, card.tabItem.width, card.tabItem.width * thumb.height / thumb.width)
                        live: false
                        hideSource: false
                    }
                    Item {
                        id: mask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        Rectangle { anchors.fill: parent; radius: card.thumbRadius }
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: tex
                        maskEnabled: true
                        maskSource: mask
                    }
                }
            }

            // Close: a 24 pt material circle in the top right corner, 44 pt target.
            Item {
                objectName: "tabCardClose"
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Close tab")
                x: parent.width - card.closeInset - card.closeSize
                y: card.closeInset
                width: card.closeSize
                height: card.closeSize
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: KitTheme.chromeFill
                    border.width: KitTheme.hairline
                    border.color: KitTheme.separator
                    KitIcon { anchors.centerIn: parent; name: "xmark"; size: 10; strokeWidth: 3; color: KitTheme.secondaryLabel }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -(44 - card.closeSize) / 2
                    onClicked: { KitHaptics.impact(KitHaptics.Light); card.close() }
                }
            }
        }

        // Title strip below the thumbnail: favicon plate + one line of title.
        Row {
            y: thumb.height + card.titleGap
            width: parent.width
            height: card.titleHeight
            spacing: 6
            Rectangle {
                objectName: "tabCardFavicon"
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                height: 16
                radius: 4
                color: card.host !== "" ? card.plateColor : KitTheme.gray
                KitText {
                    anchors.centerIn: parent
                    text: card.host !== "" ? card.host.charAt(0).toUpperCase() : ""
                    font.family: KitTheme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: "white"
                }
                KitIcon {
                    anchors.centerIn: parent
                    visible: card.host === ""
                    name: card.isPrivate ? "moon" : "star"
                    size: 10
                    color: "white"
                }
            }
            KitText {
                objectName: "tabCardTitle"
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 16 - parent.spacing
                text: card.title
                font.family: KitTheme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: card.isPrivate ? "white" : KitTheme.label
                horizontalAlignment: Text.AlignLeft
            }
        }

        // Sideways swipe closes: past 40 % of the card width or faster than 600 pt/s, else springs back.
        DragHandler {
            id: swipeClose
            target: null
            yAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    drag.snapTo(drag.value)
                    return
                }
                const v = centroid.velocity.x
                const far = Math.abs(drag.value) > card.width * card.closeFraction
                const fast = Math.abs(v) > card.closeSpeed && Math.sign(v) === Math.sign(drag.value)
                if (far || fast) {
                    KitHaptics.impact(KitHaptics.Light)
                    card._closing = true
                    const dir = drag.value !== 0 ? Math.sign(drag.value) : Math.sign(v)
                    drag.animateTo(dir < 0 ? -card.width * 1.4 : card.width * 1.4, v)
                } else {
                    drag.animateTo(0, v)
                }
            }
            onTranslationChanged: if (active) drag.snapTo(translation.x)
        }
    }
}
