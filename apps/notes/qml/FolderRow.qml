import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Folder row: a plain 24 pt glyph in the Notes tint instead of the Kit's coloured tile (local
// until ListRow has a plain-glyph variant, kit-notes request 10). The Kit tile keeps the text
// column aligned; this item covers it with the glyph on the row background.
ListRow {
    id: root
    property string glyph: "folder"
    iconName: glyph
    iconColor: "transparent"

    property Item _glyphCover: Rectangle {
        parent: root
        x: KitTheme.margin - 2
        y: (root.height - height) / 2
        width: KitTheme.iconTile + 4
        height: KitTheme.iconTile + 4
        color: root.pressed ? Qt.tint(KitTheme.groupedRowBackground, KitTheme.pressedFill) : KitTheme.groupedRowBackground
        KitIcon {
            objectName: "folderGlyph"
            anchors.centerIn: parent
            name: root.glyph
            size: 24
            color: NotesTheme.tint
        }
    }
}
