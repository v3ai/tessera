import QtQuick
import QtQuick.Effects
import Tessera.Kit
import "Art.js" as Art

// Cover art: the album's picture when it has one, else a gradient drawn from the album seed so
// every album still looks distinct and stable.
//   CoverArt { width: 120; height: 120; source: album.art; seed: album.seed }
Item {
    id: root
    property url source
    property string seed
    property real radius: KitTheme.radius.small
    property bool round: false                  // circle (artists)
    property bool raised: false                 // soft shadow under the art
    property bool showNote: true
    readonly property bool hasPicture: source.toString() !== "" && pic.item && pic.item.status === Image.Ready
    readonly property real _hue: Art.hue(seed)
    readonly property real _r: round ? Math.min(width, height) / 2 : radius

    implicitWidth: 44
    implicitHeight: 44

    // Soft shadow: stacked translucent rounded rects (no shader effect, works on every renderer).
    Repeater {
        model: root.raised ? 8 : 0
        Rectangle {
            required property int index
            anchors.fill: parent
            anchors.margins: -index * 2.5
            anchors.topMargin: -index * 2.5 + 10
            anchors.bottomMargin: -index * 2.5 - 10
            radius: root._r + index * 2.5
            color: "#000000"
            opacity: (KitTheme.dark ? 0.10 : 0.035) * (1 - index / 9)
        }
    }

    Rectangle {
        id: back
        anchors.fill: parent
        radius: root._r
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.hsla(root._hue, 0.58, KitTheme.dark ? 0.46 : 0.62, 1) }
            GradientStop { position: 1; color: Qt.hsla((root._hue + 0.08) % 1, 0.66, KitTheme.dark ? 0.27 : 0.44, 1) }
        }
        Glyph {
            visible: root.showNote
            anchors.centerIn: parent
            glyph: "note"
            size: Math.min(root.width, root.height) * 0.42
            strokeWidth: 1.8
            color: Qt.rgba(1, 1, 1, 0.82)
        }
    }

    Loader {
        id: pic
        anchors.fill: parent
        active: root.source.toString() !== ""
        sourceComponent: Image {
            source: root.source
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: Math.ceil(root.width * 2)
            sourceSize.height: Math.ceil(root.height * 2)
            cache: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: KitMotion.normal } }
            layer.enabled: status === Image.Ready
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: maskItem
            }
        }
    }
    Rectangle {
        id: maskItem
        anchors.fill: parent
        radius: root._r
        visible: false
        layer.enabled: true
    }

    Rectangle {
        anchors.fill: parent
        radius: root._r
        color: "transparent"
        border.width: KitTheme.hairline
        border.color: KitTheme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.12)
    }
}
