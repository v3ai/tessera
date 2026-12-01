import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// "Move to" picker: one row per folder, the current one checked.
Sheet {
    id: sheet
    property string noteId
    property string current
    signal moved(string folderId)

    title: "Move to"
    detents: ["medium", "large"]

    leading: NavButton {
        tint: NotesTheme.barTint
        objectName: "moveCancel"
        text: "Cancel"
        onClicked: sheet.dismiss()
    }

    function open(id) {
        noteId = id
        current = NoteStore.info(id).folder
        present("medium")
    }

    InsetGroupedList {
        anchors.fill: parent
        topPadding: KitTheme.spacing.m
        ListSection {
            Repeater {
                model: NoteStore.folders.filter(f => f.kind === "folder" || f.kind === "default")
                delegate: ListRow {
                    required property var modelData
                    objectName: "moveRow_" + modelData.id
                    iconName: "folder"
                    iconColor: KitTheme.yellow
                    title: modelData.name
                    value: String(modelData.count)
                    checkmark: modelData.id === sheet.current
                    onClicked: {
                        NoteStore.moveToFolder(sheet.noteId, modelData.id)
                        KitHaptics.selection()
                        sheet.moved(modelData.id)
                        sheet.dismiss()
                    }
                }
            }
        }
    }
}
