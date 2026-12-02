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

    // MultiEffect masking needs the GL/RHI scene graph; on the software backend the picture is
    // instead covered by a rounded "frame" (see below) so corners still look rounded.
    readonly property bool _gl: GraphicsInfo.api !== GraphicsInfo.Software
    implicitWidth: 44
    implicitHeight: 44

    // Soft shadow: many faint concentric rounded rects (no shader effect, works on every
    // renderer). Offset downward and shrunk at the sides so it hugs the rounded corners.
    Repeater {
        model: root.raised ? 20 : 0
        Rectangle {
            required property int index
            readonly property real grow: index * 1.1
            x: -grow * 0.8
            width: parent.width + grow * 1.6
            y: -grow + 8
            height: parent.height + grow * 2 - 4
            radius: root._r + grow
            color: "#000000"
            opacity: (KitTheme.dark ? 0.045 : 0.016) * Math.pow(1 - index / 21, 1.5)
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
            layer.enabled: status === Image.Ready && root._gl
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
        // An offscreen texture only while a picture is masked with it (gradient covers need none).
        layer.enabled: root.hasPicture && root._gl
    }

    // Hairline edge (also tidies the border on software-rendered covers).
    Rectangle {
        anchors.fill: parent
        radius: root._r
        color: "transparent"
        border.width: KitTheme.hairline
        border.color: KitTheme.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.12)
    }
}
