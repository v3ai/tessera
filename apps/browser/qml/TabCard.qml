// TabCard - one tab in the overview grid: title bar with a close button over a live thumbnail.
// Drag it sideways to close it (it follows the finger and flies off past the threshold).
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
    signal selected()
    signal closeRequested()

    readonly property bool _gl: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property var _palette: [KitTheme.blue, KitTheme.green, KitTheme.orange, KitTheme.pink, KitTheme.teal, KitTheme.indigo, KitTheme.purple]

    function refresh() { if (thumbLoader.item) thumbLoader.item.refresh() }
    function close() {
        _closing = true
        drag.animateTo(-card.width * 1.4, -1200)
    }
    property bool _closing: false

    width: 172
    height: 34 + thumbHeight + 6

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
        }

        Rectangle {
            id: plate
            anchors.fill: parent
            radius: 16
            color: KitTheme.tertiaryBackground
            border.width: card.current ? 2.5 : KitTheme.hairline
            border.color: card.current ? KitTheme.accent : KitTheme.separator
        }

        Row {
            x: 10
            width: parent.width - 20
            height: 34
            spacing: 6
            KitText {
                objectName: "tabCardTitle"
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 28 - 6
                text: card.title
                font.family: KitTheme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Item {
                objectName: "tabCardClose"
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 34
                Rectangle {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    radius: 10
                    color: KitTheme.fill
                    KitIcon { anchors.centerIn: parent; name: "xmark"; size: 11; strokeWidth: 3; color: KitTheme.secondaryLabel }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    onClicked: { KitHaptics.impact(KitHaptics.Light); card.close() }
                }
            }
        }

        // Thumbnail area, rounded inside the card.
        Item {
            id: thumb
            x: 6
            y: 34
            width: parent.width - 12
            height: card.thumbHeight

            // Software renderer: an initial on a tinted plate.
            Rectangle {
                anchors.fill: parent
                radius: 11
                visible: !card._gl || card.tabItem === null
                color: card.tabItem && card.tabItem.showsStart ? KitTheme.secondaryBackground
                       : Qt.tint(KitTheme.background, Qt.rgba(plateColor.r, plateColor.g, plateColor.b, KitTheme.dark ? 0.35 : 0.2))
                readonly property color plateColor: card.host !== "" ? card._palette[Mock.hash(card.host) % card._palette.length] : KitTheme.gray
                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    KitIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: card.host === ""
                        name: card.isPrivate ? "moon" : "star"
                        size: 34
                        color: KitTheme.secondaryLabel
                    }
                    KitText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: card.host !== ""
                        text: card.host.charAt(0).toUpperCase()
                        font.family: KitTheme.fontFamily
                        font.pixelSize: 54
                        font.weight: Font.DemiBold
                        color: parent.parent.plateColor
                    }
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
                        Rectangle { anchors.fill: parent; radius: 11 }
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: tex
                        maskEnabled: true
                        maskSource: mask
                    }
                }
            }
        }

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
                const projected = KitMotion.project(drag.value, v)
                if (Math.abs(projected) > card.width * 0.65) {
                    KitHaptics.impact(KitHaptics.Light)
                    card._closing = true
                    drag.animateTo(projected < 0 ? -card.width * 1.4 : card.width * 1.4, v)
                } else {
                    drag.animateTo(0, v)
                }
            }
            onTranslationChanged: if (active) drag.snapTo(translation.x)
        }
    }
}
