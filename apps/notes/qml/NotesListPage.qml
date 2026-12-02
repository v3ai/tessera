import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// The notes of one folder (or All Notes / Recently Deleted): pinned section, date sections,
// search, swipe actions, long-press menu and a list / gallery switch.
Page {
    id: page
    objectName: "notesListPage"

    property string folderId: "all"
    property string viewMode: NoteStore.viewMode()                 // "list" | "grid"
    readonly property bool trashMode: folderId === "trash"
    readonly property bool searching: NoteStore.searchText !== ""
    property string menuNote: ""                      // note the menu / sheets act on
    property var menuInfo: ({})
    readonly property real barHeight: bottomBar.height

    title: NoteStore.folderName
    flickable: viewMode === "grid" ? gridView : listView

    Component.onCompleted: NoteStore.folder = folderId
    Component.onDestruction: NoteStore.searchText = ""

    function openNote(id) {
        if (trashMode) {
            menuNote = id
            trashSheet.present()
            return
        }
        stack.push(Qt.resolvedUrl("EditorPage.qml"), { noteId: id })
    }
    function newNote() {
        stack.push(Qt.resolvedUrl("EditorPage.qml"), { noteId: "", folderId: folderId === "all" || folderId === "trash" ? "notes" : folderId })
    }
    function showMenu(item, x, y, id) {
        menuNote = id
        menuInfo = NoteStore.info(id)
        if (trashMode)
            noteMenu.popupFrom(item, x, y, [{ text: "Restore", icon: "refresh" }, { text: "Delete Forever", icon: "trash", destructive: true }])
        else
            noteMenu.popupFrom(item, x, y, [
                { text: menuInfo.pinned ? "Unpin" : "Pin", icon: "star" },
                { text: "Move to…", icon: "folder" },
                { text: "Share", icon: "share" },
                { text: "Delete", icon: "trash", destructive: true }
            ])
    }
    function swipeAction(name, id) {
        if (name === "pin") {
            NoteStore.togglePinned(id)
            KitHaptics.selection()
        } else if (name === "delete") {
            NoteStore.trash(id)
            KitHaptics.notification(KitHaptics.Warning)
        } else if (name === "restore") {
            NoteStore.restore(id)
            KitHaptics.selection()
        } else if (name === "forever") {
            NoteStore.remove(id)
            KitHaptics.notification(KitHaptics.Warning)
        }
    }
    function setMode(mode) {
        if (mode === viewMode)
            return
        viewMode = mode
        NoteStore.setViewMode(mode)
        Qt.callLater(scrollToTop)
    }

    trailing: [
        NavButton {
            objectName: "emptyTrashButton"
            visible: page.trashMode && NoteStore.count > 0
            text: "Empty"
            destructive: true
            onClicked: emptyAlert.present()
        },
        GlyphButton {
            objectName: "viewToggle"
            Accessible.name: page.viewMode === "list" ? qsTr("Grid view") : qsTr("List view")
            visible: !page.trashMode
            path: page.viewMode === "list" ? "M4 4h6v6H4z M14 4h6v6h-6z M4 14h6v6H4z M14 14h6v6h-6z" : "M8 6h13 M8 12h13 M8 18h13 M3.5 6h.01 M3.5 12h.01 M3.5 18h.01"
            onClicked: {
                KitHaptics.selection()
                page.setMode(page.viewMode === "list" ? "grid" : "list")
            }
        }
    ]

    // ---------------------------------------------------------------- list view
    NoteListView {
        id: listView
        objectName: "noteList"
        anchors.fill: parent
        visible: page.viewMode === "list"
        topMargin: page.headerHeight
        bottomPadding: page.barHeight + KitTheme.spacing.l
        model: NoteStore
        sectionProperty: "section"

        header: Item {
            width: listView.width
            height: 52
            SearchField {
                objectName: "searchField"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                text: NoteStore.searchText
                placeholder: "Search"
                onTextEdited: (t) => NoteStore.searchText = t
                onCancelled: NoteStore.searchText = ""
            }
        }

        rowDelegate: Component {
            SwipeRow {
                id: sw
                required property var model
                required property int index
                objectName: "noteSwipe"
                actions: page.trashMode
                    ? [{ name: "forever", text: "Delete", color: KitTheme.red }, { name: "restore", text: "Restore", color: KitTheme.blue }]
                    : [{ name: "delete", text: "Delete", color: KitTheme.red },
                       { name: "pin", text: sw.model.pinned ? "Unpin" : "Pin", color: KitTheme.orange }]
                onTriggered: (name) => page.swipeAction(name, sw.model.noteId)
                NoteRow {
                    id: noteRow
                    objectName: "noteRow"
                    title: sw.model.title
                    dateText: sw.model.dateText
                    snippet: sw.model.snippet
                    pinned: sw.model.pinned
                    showFolder: page.folderId === "all" || page.searching
                    folderName: sw.model.folderName
                    onClicked: page.openNote(sw.model.noteId)
                    onLongPressed: (x, y) => page.showMenu(noteRow, x, y, sw.model.noteId)
                }
            }
        }
    }

    // ---------------------------------------------------------------- gallery view
    GridView {
        id: gridView
        objectName: "noteGrid"
        anchors.fill: parent
        visible: page.viewMode === "grid"
        clip: true
        currentIndex: -1
        keyNavigationEnabled: false
        topMargin: page.headerHeight
        bottomMargin: page.barHeight + KitTheme.spacing.l
        leftMargin: KitTheme.spacing.s
        rightMargin: KitTheme.spacing.s
        cellWidth: (width - leftMargin - rightMargin) / 2
        cellHeight: cellWidth * 1.12
        boundsBehavior: Flickable.DragAndOvershootBounds
        model: NoteStore

        Rectangle {
            parent: gridView
            z: -1
            anchors.fill: parent
            color: KitTheme.groupedBackground
        }
        header: Item {
            width: gridView.width - gridView.leftMargin - gridView.rightMargin
            height: 52
            SearchField {
                objectName: "gridSearchField"
                x: KitTheme.margin - KitTheme.spacing.s
                y: 8
                width: parent.width - 2 * (KitTheme.margin - KitTheme.spacing.s)
                text: NoteStore.searchText
                placeholder: "Search"
                onTextEdited: (t) => NoteStore.searchText = t
                onCancelled: NoteStore.searchText = ""
            }
        }
        delegate: NoteCard {
            id: noteCard
            required property var model
            objectName: "noteCard"
            width: gridView.cellWidth
            height: gridView.cellHeight
            title: model.title
            preview: model.preview
            dateText: model.dateText
            pinned: model.pinned
            onClicked: page.openNote(model.noteId)
            onLongPressed: (x, y) => page.showMenu(noteCard, x, y, model.noteId)
        }
    }

    EmptyState {
        objectName: "emptyState"
        anchors.fill: parent
        anchors.topMargin: page.headerHeight + 60
        anchors.bottomMargin: page.barHeight
        visible: NoteStore.count === 0
        iconName: page.searching ? "search" : (page.trashMode ? "trash" : "pencil")
        title: page.searching ? "No Results" : (page.trashMode ? "Nothing deleted" : "No notes yet")
        message: page.searching ? "Nothing matches “" + NoteStore.searchText + "”."
                                : (page.trashMode ? "Deleted notes stay here until you empty it." : "Tap the pencil to write your first note.")
        actionText: page.searching || page.trashMode ? "" : "New Note"
        onAction: page.newNote()
    }

    BottomBar {
        id: bottomBar
        objectName: "notesBar"
        KitText {
            objectName: "countLabel"
            anchors.centerIn: parent
            text: NoteStore.count === 1 ? "1 Note" : NoteStore.count + " Notes"
            font: KitTheme.footnote
            color: KitTheme.secondaryLabel
        }
        GlyphButton {
            objectName: "composeButton"
            visible: !page.trashMode
            anchors.right: parent.right
            anchors.rightMargin: KitTheme.spacing.s
            anchors.verticalCenter: parent.verticalCenter
            path: NotesTheme.composeGlyph
            Accessible.name: qsTr("New Note")
            onClicked: page.newNote()
        }
    }

    // ---------------------------------------------------------------- overlays
    ContextMenu {
        id: noteMenu
        objectName: "noteMenu"
        anchors.fill: parent
        onTriggered: (i) => {
            const id = page.menuNote
            if (page.trashMode) {
                page.swipeAction(i === 0 ? "restore" : "forever", id)
            } else if (i === 0) {
                page.swipeAction("pin", id)
            } else if (i === 1) {
                moveSheet.open(id)
            } else if (i === 2) {
                shareSheet.open(NoteStore.body(id))
            } else {
                page.swipeAction("delete", id)
            }
        }
    }
    MoveSheet {
        id: moveSheet
        objectName: "moveSheet"
        anchors.fill: parent
    }
    ShareSheet {
        id: shareSheet
        objectName: "shareSheet"
        anchors.fill: parent
    }
    ActionSheet {
        id: trashSheet
        objectName: "trashSheet"
        anchors.fill: parent
        title: "Recently Deleted"
        message: "Restore this note to open it, or delete it for good."
        actions: [{ text: "Restore" }, { text: "Delete Forever", destructive: true }]
        onTriggered: (i) => page.swipeAction(i === 0 ? "restore" : "forever", page.menuNote)
    }
    Alert {
        id: emptyAlert
        objectName: "emptyTrashAlert"
        anchors.fill: parent
        title: "Delete all notes?"
        message: "This cannot be undone."
        actions: [{ text: "Cancel" }, { text: "Delete All", destructive: true, bold: true }]
        onTriggered: (i) => {
            if (i === 1) {
                NoteStore.emptyTrash()
                KitHaptics.notification(KitHaptics.Warning)
            }
        }
    }
}
