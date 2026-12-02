import QtQuick
import Tessera.Kit
import TesseraApp.Music

// The mini player: a 52 pt capsule floating 8 pt above the tab bar (12 pt side insets) with the
// artwork, title / artist, play-pause and next. Tap opens Now Playing; dragging it up pulls the card
// out 1:1 (its top edge follows the finger) and the release velocity decides open or back.
//   MiniPlayer { nowPlaying: np }
Item {
    id: root
    objectName: "miniPlayer"
    property Item nowPlaying                    // NowPlayingCard (beginDrag / dragTopTo / endDrag / open)
    readonly property real cardHeight: 52
    readonly property real fullHeight: cardHeight + 16      // 8 pt above the tab bar + 8 pt above the capsule
    readonly property alias capsule: card
    readonly property alias art: art
    signal expand()

    implicitHeight: fullHeight
    implicitWidth: 393

    // Soft shadow (y 4, blur 16): faint concentric capsules, no shader effect.
    Repeater {
        model: 6
        Rectangle {
            required property int index
            x: card.x - index * 1.5
            y: card.y + 4 - index * 1.5 + index
            width: card.width + index * 3
            height: card.height + index * 3
            radius: height / 2
            color: "#000000"
            opacity: (KitTheme.dark ? 0.30 : 0.12) / 6 * (1 - index / 7)
        }
    }
    Rectangle {
        id: card
        objectName: "miniCard"
        x: 12
        y: 8
        width: parent.width - 24
        height: root.cardHeight
        radius: height / 2
        // Opaque: the software renderer has no blur, and list text must not read through the capsule
        // (the material/blur version is a Kit request).
        color: Qt.tint(KitTheme.groupedRowBackground, KitTheme.chromeFill)
        border.width: 0.5
        border.color: KitTheme.separator
        Accessible.role: Accessible.Button
        Accessible.name: "Now playing: " + (Player.current.title ?? "") + " by " + (Player.current.artist ?? "")

        scale: area.pressed && !area.dragging ? 0.985 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

        CoverArt {
            id: art
            objectName: "miniArt"
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 36
            radius: 8
            source: Player.current.art ?? ""
            seed: Player.current.seed ?? ""
        }
        Column {
            x: art.x + art.width + 10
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
                elide: Text.ElideRight
            }
            KitText {
                width: parent.width
                text: Player.current.artist ?? ""
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                elide: Text.ElideRight
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            preventStealing: true
            property bool dragging: false
            property real startY: 0
            property real lastY: 0
            property real lastT: 0
            property real vy: 0
            function windowY(m) { return mapToItem(root.nowPlaying ? root.nowPlaying : root, m.x, m.y).y }
            onPressed: (m) => {
                dragging = false
                startY = windowY(m)
                lastY = startY
                lastT = Date.now()
                vy = 0
            }
            onPositionChanged: (m) => {
                if (!pressed)
                    return
                const y = windowY(m)
                const now = Date.now(), dt = now - lastT
                if (dt > 0) {
                    vy = vy * 0.4 + 0.6 * (y - lastY) / dt * 1000
                    lastY = y
                    lastT = now
                }
                if (!dragging) {
                    if (startY - y < 10 || !root.nowPlaying)       // 10 pt slop, upward only
                        return
                    dragging = true
                    root.nowPlaying.beginDrag()
                }
                root.nowPlaying.dragTopTo(y)
            }
            onReleased: {
                if (dragging) {
                    dragging = false
                    // A finger that rested before letting go has no velocity left.
                    root.nowPlaying.endDrag(Date.now() - lastT > 100 ? 0 : vy, true)
                } else {
                    root.expand()
                }
            }
            onCanceled: {
                if (dragging) {
                    dragging = false
                    root.nowPlaying.endDrag(0, true)
                }
            }
        }
        // Play / pause: cross-fade + scale 0.6 -> 1.0 on the swap.
        Item {
            id: playPause
            objectName: "miniPlayPause"
            x: nextButton.x - width
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            height: 44
            Accessible.role: Accessible.Button
            Accessible.name: Player.playing ? "Pause" : "Play"
            readonly property string glyph: Player.playing ? "pause" : "play"
            onGlyphChanged: { ppSwap.snapTo(0); ppSwap.animateTo(1, 0) }
            KitSpring { id: ppSwap; value: 1; preset: KitMotion.snappy; epsilon: 0.0005 }
            Glyph {
                anchors.centerIn: parent
                glyph: playPause.glyph
                size: 22
                color: KitTheme.label
                scale: (ppTouch.pressed ? 0.85 : 1) * (0.6 + 0.4 * ppSwap.value)
                opacity: KitMotion.clamp(ppSwap.value, 0, 1) * (ppTouch.pressed ? 0.6 : 1)
            }
            MouseArea { id: ppTouch; anchors.fill: parent; onClicked: Player.toggle(); onDoubleClicked: Player.toggle() }
        }
        GlyphButton {
            id: nextButton
            objectName: "miniNext"
            accessibleName: qsTr("Next")
            x: parent.width - width - 8
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            height: 44
            glyph: "next"
            size: 22
            enabled: Player.hasNext
            onClicked: Player.next()
        }
    }
}
