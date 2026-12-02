// AlbumTile - one album: square cover (radius 10), name (15 pt) and count (13 pt secondary).
//   AlbumTile { album: modelData; size: 170; onClicked: ... }
import QtQuick
import Tessera.Kit
import TesseraApp.Photos

Item {
    id: tile
    Accessible.role: Accessible.Button
    Accessible.name: (tile.album.name || "") + ", " + String(tile.album.count || 0)
    Accessible.onPressAction: tile.clicked()
    property var album: ({})
    property real size: 170
    signal clicked()

    width: size
    height: size + 44
    Rectangle {
        id: cover
        width: tile.size
        height: tile.size
        radius: 10
        color: KitTheme.tertiaryFill
        clip: true
        scale: area.pressed ? 0.96 : 1
        Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy } }
        Image {
            anchors.fill: parent
            visible: (tile.album.cover || "") !== ""
            source: tile.album.cover || ""
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: Math.ceil(tile.size)     // points: the Image scales it to pixels
            sourceSize.height: Math.ceil(tile.size)
        }
        KitIcon {
            anchors.centerIn: parent
            visible: (tile.album.cover || "") === ""
            name: "folder"
            size: 40
            strokeWidth: 1.5
            color: KitTheme.tertiaryLabel
        }
    }
    Column {
        y: cover.height + 5
        width: parent.width
        KitText {
            width: parent.width
            text: tile.album.name || ""
            font.family: KitTheme.fontFamily
            font.pixelSize: 15
            elide: Text.ElideRight
        }
        KitText {
            width: parent.width
            text: String(tile.album.count || 0)
            font.family: KitTheme.fontFamily
            font.pixelSize: 13
            color: KitTheme.secondaryLabel
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        onClicked: tile.clicked()
        onDoubleClicked: tile.clicked()
    }
}
