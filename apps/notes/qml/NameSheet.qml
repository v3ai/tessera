import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Sheet with one text field: used to name a new folder or rename one.
//   sheet.open("", "")            new
//   sheet.open("f12", "Work")     rename
Sheet {
    id: sheet
    property string folderId
    property alias text: field.text
    signal accepted(string folderId, string name)

    title: folderId === "" ? "New Folder" : "Rename Folder"
    detents: ["medium"]
    mediumFraction: 0.45

    leading: NavButton {
        tint: NotesTheme.barTint
        objectName: "nameCancel"
        text: "Cancel"
        onClicked: sheet.dismiss()
    }
    trailing: NavButton {
        tint: NotesTheme.barTint
        objectName: "nameSave"
        text: "Save"
        bold: true
        enabled: field.text.trim() !== ""
        onClicked: sheet._save()
    }

    function open(id, name) {
        folderId = id
        field.text = name
        present("medium")
        focusTimer.restart()
    }
    function _save() {
        const n = field.text.trim()
        if (n === "")
            return
        accepted(folderId, n)
        dismiss()
    }

    Timer {
        id: focusTimer
        interval: 350
        onTriggered: {
            field.forceActiveFocus()
            field.selectAll()
        }
    }

    Rectangle {
        x: KitTheme.insetMargin
        y: KitTheme.spacing.xl
        width: parent.width - 2 * KitTheme.insetMargin
        height: 44
        radius: KitTheme.radius.medium + 2
        color: KitTheme.groupedRowBackground

        TextInput {
            id: field
            objectName: "nameField"
            anchors.fill: parent
            anchors.leftMargin: KitTheme.margin
            anchors.rightMargin: KitTheme.margin
            verticalAlignment: TextInput.AlignVCenter
            color: KitTheme.label
            font: KitTheme.body
            selectionColor: NotesTheme.selection
            selectedTextColor: KitTheme.label
            clip: true
            maximumLength: 60
            EnterKey.type: Qt.EnterKeyDone
            onAccepted: sheet._save()
        }
        KitText {
            anchors.left: parent.left
            anchors.leftMargin: KitTheme.margin
            anchors.verticalCenter: parent.verticalCenter
            visible: field.text === ""
            text: "Name"
            color: KitTheme.tertiaryLabel
        }
    }
}
