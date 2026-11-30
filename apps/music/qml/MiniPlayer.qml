import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The bar above the tab bar: what is playing, play / pause and next. Tap or swipe up to expand.
Item {
    id: root
    objectName: "miniPlayer"
    readonly property real cardHeight: 56
    readonly property real fullHeight: cardHeight + 10
    signal expand()

    implicitHeight: fullHeight
    implicitWidth: 393

    // soft shadow
    Repeater {
        model: 3
        Rectangle {
            required property int index
            x: card.x - index * 2
            y: card.y + 2 + index
            width: card.width + index * 4
            height: card.height + index * 2
            radius: card.radius + index * 2
            color: "#000000"
            opacity: (KitTheme.dark ? 0.22 : 0.07) * (1 - index * 0.25)
        }
    }
    Rectangle {
        id: card
        objectName: "miniCard"
        x: 8
        y: 4
        width: parent.width - 16
        height: root.cardHeight
        radius: 16
        color: KitTheme.dark ? "#2A2A2C" : "#FFFFFF"
        border.width: KitTheme.hairline
        border.color: KitTheme.separator
        clip: true

        scale: area.pressed ? 0.985 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

        CoverArt {
            id: art
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 40
            radius: 8
            source: Player.current.art ?? ""
            seed: Player.current.seed ?? ""
        }
        Column {
            x: art.x + art.width + 12
            anchors.verticalCenter: parent.verticalCenter
            width: playPause.x - x - 4
            spacing: 0
            KitText {
                objectName: "miniTitle"
                width: parent.width
                text: Player.current.title ?? ""
                font.family: KitTheme.fontFamily
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }
            KitText {
                width: parent.width
                text: Player.current.artist ?? ""
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            onClicked: root.expand()
            onDoubleClicked: root.expand()
            // an upward flick expands too
            property real startY
            onPressed: (m) => startY = m.y
            onPositionChanged: (m) => { if (pressed && startY - m.y > 24) { startY = 1e9; root.expand() } }
        }
        GlyphButton {
            id: playPause
            objectName: "miniPlayPause"
            x: nextButton.x - width
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 48
            glyph: Player.playing ? "pause" : "play"
            size: 24
            onClicked: Player.toggle()
        }
        GlyphButton {
            id: nextButton
            objectName: "miniNext"
            x: parent.width - width - 4
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 48
            glyph: "next"
            size: 24
            enabled: Player.hasNext
            onClicked: Player.next()
        }
        // progress hairline
        Rectangle {
            x: 14
            y: parent.height - 3
            width: (parent.width - 28) * (Player.duration > 0 ? Player.position / Player.duration : 0)
            height: 2
            radius: 1
            color: KitTheme.pink
            opacity: 0.9
        }
    }
}
