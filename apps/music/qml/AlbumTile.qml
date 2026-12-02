import QtQuick
import Tessera.Kit
import TesseraApp.Music

// A square album cover with title and artist under it (grids).
Item {
    id: tile
    Accessible.role: Accessible.Button
    Accessible.name: [tile.album.title ?? "", tile.showArtist ? (tile.album.artist ?? "") : ""].filter(s => s !== "").join(", ")
    Accessible.onPressAction: tile.clicked()
    property var album: ({})
    property bool showArtist: true
    readonly property real cover: width
    signal clicked()
    signal longPressed(real x, real y)

    implicitWidth: 160
    implicitHeight: cover + 8 + col.implicitHeight

    Item {
        id: lift
        anchors.fill: parent
        scale: area.pressed ? 0.965 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }

        CoverArt {
            id: art
            width: tile.cover
            height: tile.cover
            radius: KitTheme.radius.medium
            source: tile.album.art ?? ""
            seed: tile.album.seed ?? ""
        }
        Column {
            id: col
            y: art.height + 8
            width: parent.width
            spacing: 1
            KitText {
                objectName: "tileTitle"
                width: parent.width
                text: tile.album.title ?? ""
                font.family: KitTheme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Medium
            }
            KitText {
                visible: tile.showArtist
                width: parent.width
                text: tile.album.artist ?? ""
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
            }
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: tile.clicked()
        onDoubleClicked: tile.clicked()
        onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); tile.longPressed(m.x, m.y) }
    }
}
