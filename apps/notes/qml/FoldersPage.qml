import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// Root page: All Notes, the folders with their note counts, Recently Deleted.
Page {
    id: page
    objectName: "foldersPage"
    title: "Folders"

    readonly property var all: NoteStore.folders.length > 0 ? NoteStore.folders[0] : ({ id: "all", name: "All Notes", count: 0 })
    readonly property var trashFolder: NoteStore.folders.length > 1 ? NoteStore.folders[NoteStore.folders.length - 1] : ({ id: "trash", name: "Recently Deleted", count: 0 })
    readonly property var userFolders: NoteStore.folders.length > 2 ? NoteStore.folders.slice(1, NoteStore.folders.length - 1) : []
    property string pendingDelete: ""

    function openFolder(id) {
        stack.push(Qt.resolvedUrl("NotesListPage.qml"), { folderId: id })
    }
    function newNote() {
        stack.push(Qt.resolvedUrl("EditorPage.qml"), { noteId: "", folderId: "notes" })
    }

    InsetGroupedList {
        id: list
        objectName: "folderList"
        anchors.fill: parent
        bottomPadding: bottomBar.height + KitTheme.spacing.l

        ListSection {
            ListRow {
                objectName: "folderRow_all"
                iconName: "tray"
                iconColor: KitTheme.orange
                title: page.all.name
                value: String(page.all.count)
                chevron: true
                onClicked: page.openFolder("all")
            }
        }
        ListSection {
            header: "On this phone"
            Repeater {
                model: page.userFolders
                delegate: SwipeRow {
                    id: sw
                    required property var modelData
                    objectName: "folderSwipe_" + modelData.id
                    actions: modelData.kind === "default" ? [] : [
                        { name: "delete", text: "Delete", color: KitTheme.red },
                        { name: "rename", text: "Rename", color: KitTheme.blue }
                    ]
                    onTriggered: (name) => {
                        if (name === "rename") {
                            nameSheet.open(modelData.id, modelData.name)
                        } else {
                            page.pendingDelete = modelData.id
                            deleteSheet.title = "Delete “" + modelData.name + "”?"
                            deleteSheet.message = modelData.count > 0
                                ? "Its " + modelData.count + (modelData.count === 1 ? " note moves" : " notes move") + " to Recently Deleted."
                                : "The folder is empty."
                            deleteSheet.present()
                        }
                    }
                    ListRow {
                        objectName: "folderRow_" + sw.modelData.id
                        iconName: "folder"
                        iconColor: KitTheme.yellow
                        title: sw.modelData.name
                        value: String(sw.modelData.count)
                        chevron: true
                        onClicked: page.openFolder(sw.modelData.id)
                    }
                }
            }
        }
        ListSection {
            ListRow {
                objectName: "folderRow_trash"
                iconName: "trash"
                iconColor: KitTheme.gray
                title: page.trashFolder.name
                value: String(page.trashFolder.count)
                chevron: true
                onClicked: page.openFolder("trash")
            }
        }
    }

    BottomBar {
        id: bottomBar
        objectName: "foldersBar"
        NavButton {
            objectName: "newFolderButton"
            anchors.left: parent.left
            anchors.leftMargin: KitTheme.spacing.s
            anchors.verticalCenter: parent.verticalCenter
            iconName: "plus"
            text: "New Folder"
            onClicked: nameSheet.open("", "")
        }
        NavButton {
            objectName: "composeButton"
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.spacing.s
            anchors.verticalCenter: parent.verticalCenter
            iconName: "pencil"
            onClicked: page.newNote()
        }
    }

    NameSheet {
        id: nameSheet
        objectName: "folderNameSheet"
        anchors.fill: parent
        onAccepted: (id, name) => {
            if (id === "")
                NoteStore.createFolder(name)
            else
                NoteStore.renameFolder(id, name)
            KitHaptics.notification(KitHaptics.Success)
        }
    }
    ActionSheet {
        id: deleteSheet
        objectName: "deleteFolderSheet"
        anchors.fill: parent
        actions: [{ text: "Delete Folder", destructive: true }]
        onTriggered: (i) => {
            NoteStore.deleteFolder(page.pendingDelete)
            KitHaptics.notification(KitHaptics.Warning)
        }
    }
}
