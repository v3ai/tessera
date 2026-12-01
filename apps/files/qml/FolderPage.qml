import QtQuick
import Tessera.Kit

// One folder: list or icon view, search, multi-select, context menu, sheets for everything else.
Page {
    id: page
    objectName: "folderPage"

    property string path
    property real bottomInset: 0
    readonly property bool isTrash: path.indexOf(FilesBackend.trashPath) === 0
    property bool selecting: false
    readonly property bool hidesTabBar: selecting          // the selection toolbar replaces the tab bar
    // Room below the content: the selection toolbar, else the tab bar (bottomInset), else the home indicator.
    readonly property real barInset: selecting ? toolbarHeight : Math.max(bottomInset, KitTheme.safeBottom)
    readonly property int selectedCount: folder.selectionCount
    readonly property bool iconView: FilesBackend.viewMode === "icons"
    property var _target: []                // paths an open sheet / menu acts on

    title: selecting ? (selectedCount > 0 ? selectedCount + " Selected" : "Select Items")
                     : (isTrash ? "Trash" : FilesBackend.baseName(path))
    flickable: iconView ? grid : list

    // ---- actions ---------------------------------------------------------------------------
    function activate(i, itemPath) {
        if (selecting) {
            folder.toggleSelected(i)
            KitHaptics.selection()
            return
        }
        opener.open(itemPath)
    }
    function setSelecting(on) {
        selecting = on
        if (!on)
            folder.clearSelection()
    }
    function result(err) {
        folder.reload()
        if (err !== "") {
            KitHaptics.notification(KitHaptics.Error)
            errorAlert.message = err
            errorAlert.present()
            return false
        }
        return true
    }
    function askDelete(paths) {
        _target = paths
        deleteSheet.title = paths.length === 1
            ? (isTrash ? "Delete “" + FilesBackend.baseName(paths[0]) + "” permanently?" : "Delete “" + FilesBackend.baseName(paths[0]) + "”?")
            : (isTrash ? "Delete " + paths.length + " items permanently?" : "Delete " + paths.length + " items?")
        deleteSheet.message = isTrash ? "This cannot be undone." : "They are moved to the trash."
        deleteSheet.present()
    }
    function runDelete() {
        if (isTrash) {
            finishDelete(FilesBackend.deletePermanently(_target))
            return
        }
        const err = FilesBackend.trash(_target)
        const left = _target.filter(p => FilesBackend.exists(p))
        if (err !== "" && left.length > 0) {
            // The trash is unavailable here (e.g. removable media): never delete behind the user's back.
            folder.reload()
            _target = left
            Qt.callLater(askPermanent)
            return
        }
        finishDelete(err)
    }
    function finishDelete(err) {
        if (result(err)) {
            KitHaptics.notification(KitHaptics.Success)
            setSelecting(false)
        }
    }
    function askPermanent() {
        permanentSheet.title = _target.length === 1 ? "Can’t move “" + FilesBackend.baseName(_target[0]) + "” to the trash"
                                                    : "Can’t move " + _target.length + " items to the trash"
        permanentSheet.message = "There is no trash on this storage. Delete permanently? This cannot be undone."
        permanentSheet.present()
    }
    function askRename(p) {
        _target = [p]
        const n = FilesBackend.baseName(p)
        nameSheet.mode = "rename"
        nameSheet.footerText = ""
        nameSheet.placeholder = "Name"
        nameSheet.open("Rename", n, "Done", true)
    }
    function askNewFolder() {
        nameSheet.mode = "folder"
        nameSheet.footerText = "Created in " + FilesBackend.displayPath(path)
        nameSheet.placeholder = "Folder name"
        nameSheet.open("New Folder", "", "Create", true)
    }
    function askDestination(mode, paths) {
        _target = paths
        destSheet.choose(mode, paths, path)
    }
    function showMenu(item, x, y, i) {
        if (selecting)
            return
        const p = folder.pathAt(i)
        const row = folder.get(i)
        const fav = FilesBackend.isFavorite(p)
        _target = [p]
        const items = [
            { key: "open", text: "Open", icon: row.isDir ? "folder" : "search" },
            { key: "select", text: "Select", icon: "check" },
            { key: "rename", text: "Rename", icon: "pencil" },
            { key: "duplicate", text: "Duplicate", icon: "copy" },
            { key: "copy", text: "Copy to…", icon: "copy" },
            { key: "move", text: "Move to…", icon: "folder" },
            { key: "favorite", text: fav ? "Remove Favorite" : "Add to Favorites", icon: "star" },
            { key: "info", text: "Get Info", icon: "info" },
            { key: "delete", text: "Delete", icon: "trash", destructive: true }
        ]
        itemMenu.keys = items.map(r => r.key)
        itemMenu.index = i
        itemMenu.popupFrom(item, x, y, items)
    }
    function menuAction(key) {
        const i = itemMenu.index
        const p = _target[0]
        switch (key) {
        case "open": opener.open(p); break
        case "select": setSelecting(true); folder.setSelected(i, true); break
        case "rename": askRename(p); break
        case "duplicate": result(FilesBackend.duplicate([p])); break
        case "copy": askDestination("copy", [p]); break
        case "move": askDestination("move", [p]); break
        case "favorite": FilesBackend.setFavorite(p, !FilesBackend.isFavorite(p)); break
        case "info": infoSheet.show(p); break
        case "delete": askDelete([p]); break
        }
    }
    function swipeAction(name, p) {
        if (name === "delete")
            askDelete([p])
        else if (name === "move")
            askDestination("move", [p])
    }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    FolderModel {
        id: folder
        path: page.path
        sortKey: FilesBackend.sortKey
        ascending: FilesBackend.ascending
        showHidden: FilesBackend.showHidden
    }

    // The selection toolbar needs room below the content.
    readonly property real toolbarHeight: KitTheme.tabBarHeight + KitTheme.safeBottom

    trailing: Row {
        spacing: 0
        NavButton {
            objectName: "selectAllButton"
            visible: page.selecting
            text: page.selectedCount === folder.count && folder.count > 0 ? "None" : "All"
            onClicked: page.selectedCount === folder.count ? folder.clearSelection() : folder.selectAll()
        }
        NavButton {
            objectName: "doneButton"
            visible: page.selecting
            text: "Done"
            bold: true
            onClicked: page.setSelecting(false)
        }
        NavButton {
            objectName: "moreButton"
            visible: !page.selecting
            iconName: "ellipsis"
            onClicked: moreMenu.popupAt(page.width - 24, KitTheme.navBarHeight + 8)
        }
    }

    // ---- content ---------------------------------------------------------------------------
    Component {
        id: searchHeader
        Item {
            width: parent ? parent.width : 393
            height: 52
            SearchField {
                objectName: "searchField"
                x: KitTheme.margin
                y: 8
                width: parent.width - 2 * KitTheme.margin
                placeholder: "Search in " + (page.isTrash ? "Trash" : FilesBackend.baseName(page.path))
                text: folder.filter
                onTextEdited: (t) => folder.filter = t
            }
        }
    }

    GroupedListView {
        id: list
        objectName: "folderList"
        anchors.fill: parent
        visible: !page.iconView
        model: folder
        bottomPadding: page.barInset + KitTheme.spacing.l
        header: searchHeader
        rowDelegate: Component {
            RowSwipe {
                id: swipe
                required property var model
                required property int index
                objectName: "fileRow"
                swipeEnabled: !page.selecting
                actions: page.isTrash ? [{ name: "delete", text: "Delete", color: KitTheme.red }]
                                      : [{ name: "delete", text: "Delete", color: KitTheme.red },
                                         { name: "move", text: "Move", color: KitTheme.blue }]
                onTriggered: (name) => page.swipeAction(name, swipe.model.path)

                ListRow {
                    id: row
                    title: swipe.model.name
                    subtitle: swipe.model.detail
                    iconName: swipe.model.iconName
                    iconColor: KitTheme[swipe.model.colorName] !== undefined ? KitTheme[swipe.model.colorName] : KitTheme.gray
                    chevron: swipe.model.isDir === true && !page.selecting
                    opacity: swipe.model.hidden ? 0.6 : 1
                    onClicked: page.activate(swipe.index, swipe.model.path)
                    onLongPressed: (x, y) => page.showMenu(row, x, y, swipe.index)
                    FileTile {
                        row: row
                        kind: swipe.model.kind
                        path: swipe.model.path
                        tint: row.iconColor
                    }
                    SelectionCheck {
                        visible: page.selecting
                        checked: !!swipe.model && swipe.model.selected === true
                    }
                }
            }
        }
    }

    GridView {
        id: grid
        objectName: "folderGrid"
        anchors.fill: parent
        visible: page.iconView
        clip: true
        model: folder
        header: searchHeader
        cellWidth: Math.floor(width / 3)
        cellHeight: 124
        leftMargin: 0
        bottomMargin: page.barInset + KitTheme.spacing.l
        boundsBehavior: Flickable.DragAndOvershootBounds
        delegate: Item {
            id: cell
            required property var model
            required property int index
            objectName: "fileCell"
            width: grid.cellWidth
            height: grid.cellHeight
            FileGlyph {
                id: thumb
                x: (parent.width - width) / 2
                y: 6
                width: 96
                height: 76
                path: cell.model.path
                kind: cell.model.kind
                iconName: cell.model.iconName
                colorName: cell.model.colorName
                opacity: cell.model.hidden ? 0.6 : 1
                scale: tap.pressed ? 0.95 : 1
                Behavior on scale { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.0005 } }
            }
            SelectionCheck {
                visible: page.selecting
                x: thumb.x + thumb.width - width - 4
                y: thumb.y + thumb.height - height - 4
                checked: !!cell.model && cell.model.selected === true
            }
            KitText {
                x: 6
                y: thumb.y + thumb.height + 4
                width: parent.width - 12
                height: 34
                text: cell.model.name
                font: KitTheme.caption1
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideMiddle
            }
            MouseArea {
                id: tap
                anchors.fill: parent
                onClicked: page.activate(cell.index, cell.model.path)
                onDoubleClicked: page.activate(cell.index, cell.model.path)
                onPressAndHold: (m) => { KitHaptics.impact(KitHaptics.Medium); page.showMenu(thumb, m.x - thumb.x, m.y - thumb.y, cell.index) }
            }
        }
    }

    EmptyState {
        objectName: "emptyState"
        visible: folder.count === 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.headerHeight + 120
        width: parent.width
        height: 200
        iconName: folder.filter !== "" ? "search" : (page.isTrash ? "trash" : "folder")
        title: folder.filter !== "" ? "No results"
                                    : (!folder.readable ? "Folder unavailable" : (page.isTrash ? "Trash is empty" : "This folder is empty"))
        message: folder.filter !== "" ? "Nothing matches “" + folder.filter + "” here."
                                      : (!folder.readable ? "It may have been removed or you may not have access."
                                                          : (page.isTrash ? "Deleted items appear here." : "Use the ••• menu to add a folder."))
    }

    // Selection toolbar
    Item {
        id: toolbar
        objectName: "selectionBar"
        width: parent.width
        height: page.toolbarHeight
        y: page.selecting ? parent.height - height : parent.height + 2
        Behavior on y { KitSpringBehavior { preset: KitMotion.snappy; epsilon: 0.5 } }
        visible: y < parent.height + 1
        Rectangle { anchors.fill: parent; color: KitTheme.chromeFill }
        Rectangle { width: parent.width; height: KitTheme.hairline; color: KitTheme.separator }
        Row {
            width: parent.width
            height: KitTheme.tabBarHeight
            BarButton { objectName: "barMove"; width: parent.width / 4; text: "Move"; iconName: "folder"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: page.askDestination("move", folder.selectedPaths()) }
            BarButton { objectName: "barCopy"; width: parent.width / 4; text: "Copy"; iconName: "copy"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: page.askDestination("copy", folder.selectedPaths()) }
            BarButton { objectName: "barDuplicate"; width: parent.width / 4; text: "Duplicate"; iconName: "plus"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: { if (page.result(FilesBackend.duplicate(folder.selectedPaths()))) page.setSelecting(false) } }
            BarButton { objectName: "barDelete"; width: parent.width / 4; text: "Delete"; iconName: "trash"; destructive: true; enabled: page.selectedCount > 0
                onClicked: page.askDelete(folder.selectedPaths()) }
        }
    }

    Toast { id: toast; bottomOffset: page.barInset + 24 }

    // ---- overlays (declared here, they lift themselves into the window overlay) ---------------
    ContextMenu {
        id: moreMenu
        objectName: "moreMenu"
        anchors.fill: parent
        items: [
            { text: "Select", icon: "check" },
            { text: "New Folder", icon: "plus" },
            { text: page.iconView ? "View as List" : "View as Icons", icon: "list" },
            { text: "Sort & View…", icon: "settings" }
        ]
        onTriggered: (i) => {
            if (i === 0) page.setSelecting(true)
            else if (i === 1) page.askNewFolder()
            else if (i === 2) FilesBackend.viewMode = page.iconView ? "list" : "icons"
            else viewSheet.present("medium")
        }
    }
    ContextMenu {
        id: itemMenu
        objectName: "itemMenu"
        anchors.fill: parent
        property var keys: []
        property int index: -1
        onTriggered: (i) => page.menuAction(keys[i])
    }
    ViewSheet { id: viewSheet; anchors.fill: parent }
    NameSheet {
        id: nameSheet
        z: 10
        anchors.fill: parent
        property string mode: "rename"
        onSubmitted: (text) => {
            if (mode === "rename")
                page.result(FilesBackend.rename(page._target[0], text))
            else if (mode === "destfolder") {
                const parentDir = destSheet.cwd
                if (page.result(FilesBackend.makeFolder(parentDir, text)) && FilesBackend.exists(parentDir + "/" + text))
                    destSheet.cwd = parentDir + "/" + text
            } else
                page.result(FilesBackend.makeFolder(page.path, text))
        }
    }
    InfoSheet { id: infoSheet; anchors.fill: parent }
    DestinationSheet {
        id: destSheet
        anchors.fill: parent
        onNewFolderRequested: (dir) => {
            nameSheet.mode = "destfolder"
            nameSheet.footerText = ""
            nameSheet.placeholder = "Folder name"
            nameSheet.open("New Folder", "", "Create", true)
        }
        onChosen: (dest, mode) => {
            const err = mode === "copy" ? FilesBackend.copy(page._target, dest) : FilesBackend.move(page._target, dest)
            if (page.result(err)) {
                KitHaptics.notification(KitHaptics.Success)
                toast.show((mode === "copy" ? "Copied to " : "Moved to ") + FilesBackend.baseName(dest))
                page.setSelecting(false)
            }
        }
    }
    ActionSheet {
        id: deleteSheet
        objectName: "deleteSheet"
        anchors.fill: parent
        actions: [{ text: "Delete", destructive: true }]
        onTriggered: (i) => page.runDelete()
    }
    ActionSheet {
        id: permanentSheet
        objectName: "permanentSheet"
        anchors.fill: parent
        actions: [{ text: "Delete Permanently", destructive: true }]
        onTriggered: (i) => page.finishDelete(FilesBackend.deletePermanently(page._target))
    }
    Alert {
        id: errorAlert
        objectName: "errorAlert"
        anchors.fill: parent
        title: "Could not finish"
        actions: [{ text: "OK", bold: true }]
    }
}
