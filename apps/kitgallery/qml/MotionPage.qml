import QtQuick
import Tessera.Kit

Page {
    id: page
    title: "Motion"
    property Item gallery: null
    readonly property var presets: ["smooth", "standard", "snappy", "bouncy", "gentle"]

    KitSpring {
        id: ball
        objectName: "ballSpring"
        preset: KitMotion[page.presets[seg.currentIndex]]
    }

    Column {
        y: page.headerHeight + 16
        width: parent.width - 32
        x: 16
        spacing: 20

        SegmentedControl {
            id: seg
            objectName: "presetPicker"
            width: parent.width
            model: ["Smooth", "Standard", "Snappy", "Bouncy", "Gentle"]
            currentIndex: 3
        }
        KitText {
            width: parent.width
            text: "Tap the track: the ball springs to the touch with the chosen preset (response "
                  + ball.response.toFixed(2) + " s, damping " + ball.dampingFraction.toFixed(2) + ")."
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
        Rectangle {
            id: track
            objectName: "track"
            width: parent.width
            height: 120
            radius: KitTheme.radius.medium
            color: KitTheme.groupedRowBackground
            Rectangle {
                id: dot
                objectName: "ball"
                width: 44
                height: 44
                radius: 22
                color: KitTheme.accent
                y: (parent.height - height) / 2
                x: ball.value
            }
            MouseArea {
                anchors.fill: parent
                onPressed: (m) => ball.animateTo(KitMotion.clamp(m.x - dot.width / 2, 0, track.width - dot.width), 0)
                onPositionChanged: (m) => ball.animateTo(KitMotion.clamp(m.x - dot.width / 2, 0, track.width - dot.width))
            }
        }
    }
}
