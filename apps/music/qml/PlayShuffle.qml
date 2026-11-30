import QtQuick
import Tessera.Kit

// The "Play" and "Shuffle" buttons under an album / artist / playlist header.
Item {
    id: root
    property bool enabled: true
    signal play()
    signal shuffle()
    implicitHeight: 50
    height: 50

    PillButton {
        objectName: "playButton"
        x: KitTheme.margin
        width: (root.width - 3 * KitTheme.margin) / 2
        height: 50
        text: "Play"
        glyph: "play"
        enabled: root.enabled
        onClicked: root.play()
    }
    PillButton {
        objectName: "shuffleButton"
        x: root.width / 2 + KitTheme.margin / 2
        width: (root.width - 3 * KitTheme.margin) / 2
        height: 50
        text: "Shuffle"
        glyph: "shuffle"
        enabled: root.enabled
        onClicked: root.shuffle()
    }
}
