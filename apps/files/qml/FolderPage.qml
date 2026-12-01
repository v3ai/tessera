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
    property string renamingPath: ""        // the item whose name is being edited in place
    property string renameErrorText: ""
    property string flashPath: ""           // briefly outlined (a folder just expanded from an archive)
    readonly property bool trashDates: isTrash && FilesBackend.revision >= 0 && FilesBackend.trashHasDates()
    readonly property string footerText: page.isTrash
        ? (page.trashDates ? "Items are deleted permanently after 30 days." : "Items stay until you delete them.")
        : FilesBackend.footerText(page.path, folder.count)

    title: selecting ? (selectedCount > 0 ? selectedCount + " Selected" : "Select Items")
                     : (isTrash ? "Recently Deleted" : FilesBackend.baseName(path))
    flickable: iconView ? grid : list

    // ---- actions ---------------------------------------------------------------------------
    function activate(i, itemPath, fromItem) {
        if (selecting) {
            folder.toggleSelected(i)
            KitHaptics.selection()
            return
        }
        if (renamingPath !== "")
            return
        // An Android package is a zip too, but tapping it offers to install it (preview card).
        if (FilesBackend.kindOf(itemPath) === "archive" && !isTrash && !AndroidApps.isApk(itemPath)) {
            if (!FilesBackend.expand(itemPath)) {
                errorAlert.message = "There is no program to open archives on this phone."
                errorAlert.present()
            }
            return
        }
        opener.open(itemPath, fromItem)
    }
    // Extensions hidden unless "Show All Extensions" (the binding re-reads on the preference).
    function nameOf(name, isDir, kind) { return FilesBackend.showExtensions ? name : FilesBackend.displayName(name, isDir, kind) }

    // ---- inline rename (4.4)
    function beginRename(p) {
        renameErrorText = ""
        renamingPath = p
    }
    function commitRename(text) {
        const p = renamingPath
        if (p === "")
            return
        const problem = FilesBackend.renameProblem(p, text)
        if (problem !== "") {
            renameErrorText = problem
            KitHaptics.notification(KitHaptics.Error)
            return false
        }
        renamingPath = ""
        renameErrorText = ""
        if (text.trim() !== FilesBackend.baseName(p))
            result(FilesBackend.rename(p, text.trim()))
        return true
    }
    function cancelRename() {
        renamingPath = ""
        renameErrorText = ""
    }
    function newFolder() {
        const p = FilesBackend.makeUntitledFolder(page.path)
        folder.reload()
        if (p === "") {
            result("Could not create a folder here.")
            return
        }
        KitHaptics.impact(KitHaptics.Light)
        beginRename(p)
    }

    // ---- delete with Undo (single item) / confirm (several, trash, no trash)
    function deleteItems(paths) {
        if (isTrash || paths.length !== 1) {
            askDelete(paths)
            return
        }
        _target = paths
        const err = FilesBackend.trash(paths)
        if (err !== "" && FilesBackend.exists(paths[0])) {
            folder.reload()
            Qt.callLater(askPermanent)
            return
        }
        folder.reload()
        KitHaptics.notification(KitHaptics.Success)
        toast.show("Moved “" + FilesBackend.baseName(paths[0]) + "” to the Trash", "Undo", 4000)
    }
    function undoDelete() {
        result(FilesBackend.undoTrash())
    }

    // ---- trash (4.9)
    function recover(paths) {
        if (result(FilesBackend.recover(paths))) {
            KitHaptics.notification(KitHaptics.Success)
            toast.show(paths.length === 1 ? "Recovered “" + FilesBackend.baseName(paths[0]) + "”" : "Recovered " + paths.length + " items")
            setSelecting(false)
        }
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
    function askNewFolderNamed() {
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
        if (selecting || renamingPath !== "")
            return
        const p = folder.pathAt(i)
        const row = folder.get(i)
        const fav = FilesBackend.isFavorite(p)
        _target = [p]
        const previewable = ["image", "text", "pdf"].indexOf(row.kind) >= 0
        const items = isTrash ? [
            { key: "recover", text: "Recover", icon: "arrow-up" },
            { key: "select", text: "Select", icon: "check" },
            { key: "info", text: "Get Info", icon: "info" },
            { key: "delete", text: "Delete Now", icon: "trash", destructive: true }
        ] : [
            { key: "open", text: row.isDir ? "Open" : (previewable ? "Preview" : "Open"), icon: row.isDir ? "folder" : "search" },
            { key: "rename", text: "Rename", icon: "pencil" },
            { key: "duplicate", text: "Duplicate", icon: "plus" },
            { key: "compress", text: "Compress", icon: "tray" },
            { key: "copy", text: "Copy", icon: "copy" },
            { key: "move", text: "Move", icon: "folder" },
            { key: "favorite", text: fav ? "Remove from Favorites" : "Add to Favorites", icon: "star" },
            { key: "info", text: "Get Info", icon: "info" },
            { key: "select", text: "Select", icon: "check" },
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
        case "rename": beginRename(p); break
        case "compress":
            if (!FilesBackend.compress([p])) { errorAlert.message = "There is no program to make archives on this phone."; errorAlert.present() }
            break
        case "recover": recover([p]); break
        case "duplicate": result(FilesBackend.duplicate([p])); break
        case "copy": askDestination("copy", [p]); break
        case "move": askDestination("move", [p]); break
        case "favorite": FilesBackend.setFavorite(p, !FilesBackend.isFavorite(p)); break
        case "info": infoSheet.show(p); break
        case "delete": deleteItems([p]); break
        }
    }
    function swipeAction(name, p) {
        if (name === "delete")
            deleteItems([p])
        else if (name === "move")
            askDestination("move", [p])
    }

    FileOpener {
        id: opener
        stack: page.stack
        bottomInset: page.bottomInset
        onExternalOpened: toast.show("Opening in another app")
    }

    Connections {
        target: FilesBackend
        function onArchiveFinished(res, ok, error) {
            if (FilesBackend.parentOf(res) !== page.path)
                return
            folder.reload()
            if (!ok) {
                page.result(error)
                return
            }
            KitHaptics.notification(KitHaptics.Success)
            page.flashPath = res
            flashTimer.restart()
        }
    }
    Timer { id: flashTimer; interval: 1200; onTriggered: page.flashPath = "" }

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
            onClicked: { page.moreRows = page.buildMoreRows(); moreMenu.popupAt(page.width - 24, KitTheme.navBarHeight + 8, page.moreRows) }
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
                placeholder: "Search in " + (page.isTrash ? "Recently Deleted" : FilesBackend.baseName(page.path))
                text: folder.filter
                onTextEdited: (t) => folder.filter = t
            }
        }
    }

    function trashSubtitle(p, fallback) {
        const d = FilesBackend.trashInfo(p).daysLeft
        return d < 0 ? fallback : (d === 1 ? "1 day" : d + " days")
    }

    Component {
        id: footerComponent
        Item {
            width: parent ? parent.width : 393
            height: folder.count > 0 ? 56 : 0
            KitText {
                objectName: "folderFooter"
                visible: folder.count > 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: KitTheme.spacing.xl
                width: parent.width - 2 * KitTheme.margin
                horizontalAlignment: Text.AlignHCenter
                text: page.footerText
                font: KitTheme.footnote
                color: KitTheme.secondaryLabel
                wrapMode: Text.Wrap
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
        footer: footerComponent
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
                    title: swipe.renaming || swipe.model.name === undefined ? ""
                           : (FilesBackend.showExtensions ? swipe.model.name : FilesBackend.displayName(swipe.model.name, swipe.model.isDir, swipe.model.kind))
                    subtitle: page.isTrash ? page.trashSubtitle(swipe.model.path, swipe.model.detail) : swipe.model.detail
                    iconName: swipe.model.iconName
                    iconColor: KitTheme[swipe.model.colorName] !== undefined ? KitTheme[swipe.model.colorName] : KitTheme.gray
                    chevron: swipe.model.isDir === true && !page.selecting
                    opacity: swipe.model.hidden ? 0.6 : 1
                    onClicked: page.activate(swipe.index, swipe.model.path, tile)
                    onLongPressed: (x, y) => page.showMenu(row, x, y, swipe.index)
                    FileTile {
                        id: tile
                        row: row
                        kind: swipe.model.kind
                        path: swipe.model.path
                        tint: row.iconColor
                    }
                    SelectionCheck {
                        visible: page.selecting
                        checked: !!swipe.model && swipe.model.selected === true
                    }
                    Loader {
                        parent: row
                        z: 5
                        active: swipe.renaming
                        x: row.textLeft - 6
                        y: 6
                        width: row.width - x - KitTheme.margin
                        sourceComponent: InlineRename {
                            name: swipe.model.name
                            error: page.renameErrorText
                            onCommitted: (text) => { if (page && !page.commitRename(text)) shake() }
                            onCancelled: if (page) page.cancelRename()
                            onEdited: if (page) page.renameErrorText = ""
                        }
                    }
                }
                readonly property bool renaming: page.renamingPath === swipe.model.path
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
        cellWidth: Math.floor((width - 2 * KitTheme.margin) / 3)
        cellHeight: 150
        leftMargin: KitTheme.margin
        rightMargin: KitTheme.margin
        footer: footerComponent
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
            readonly property bool renaming: page.renamingPath === cell.model.path
            // Accent outline: a folder just expanded from an archive.
            Rectangle {
                visible: page.flashPath === cell.model.path
                anchors.fill: thumb
                anchors.margins: -4
                radius: 8
                color: "transparent"
                border.width: 2
                border.color: KitTheme.accent
            }
            Spinner {
                objectName: "archiveProgress"
                visible: FilesBackend.busyPaths.indexOf(cell.model.path) >= 0
                anchors.centerIn: thumb
                size: 20
            }
            SelectionCheck {
                visible: page.selecting
                x: thumb.x + thumb.width - width - 4
                y: thumb.y + thumb.height - height - 4
                checked: !!cell.model && cell.model.selected === true
            }
            KitText {
                id: cellName
                objectName: "cellName"
                visible: !cell.renaming
                x: 4
                y: thumb.y + thumb.height + 6
                width: parent.width - 8
                text: cell.model.name === undefined ? "" : (FilesBackend.showExtensions ? cell.model.name : FilesBackend.displayName(cell.model.name, cell.model.isDir, cell.model.kind))
                font: KitTheme.caption1
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideMiddle
            }
            KitText {
                visible: !cell.renaming
                x: 4
                y: cellName.y + cellName.height + 1
                width: parent.width - 8
                text: page.isTrash ? page.trashSubtitle(cell.model.path, "") : (cell.model.isDir ? cell.model.detail : cell.model.modifiedText)
                font.family: KitTheme.fontFamily
                font.pixelSize: KitTheme.caption1.pixelSize - 1
                color: KitTheme.secondaryLabel
                horizontalAlignment: Text.AlignHCenter
            }
            Loader {
                z: 5
                active: cell.renaming
                x: 2
                y: thumb.y + thumb.height + 2
                width: parent.width - 4
                sourceComponent: InlineRename {
                    centered: true
                    name: cell.model.name
                    error: page.renameErrorText
                    onCommitted: (text) => { if (page && !page.commitRename(text)) shake() }
                    onCancelled: if (page) page.cancelRename()
                    onEdited: if (page) page.renameErrorText = ""
                }
            }
            MouseArea {
                id: tap
                anchors.fill: parent
                onClicked: page.activate(cell.index, cell.model.path, thumb)
                onDoubleClicked: page.activate(cell.index, cell.model.path, thumb)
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
            BarButton { objectName: "barRecover"; visible: page.isTrash; width: parent.width / 2; text: "Recover"; iconName: "arrow-up"; enabled: page.selectedCount > 0
                onClicked: page.recover(folder.selectedPaths()) }
            BarButton { objectName: "barMove"; visible: !page.isTrash; width: parent.width / 4; text: "Move"; iconName: "folder"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: page.askDestination("move", folder.selectedPaths()) }
            BarButton { objectName: "barCopy"; visible: !page.isTrash; width: parent.width / 4; text: "Copy"; iconName: "copy"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: page.askDestination("copy", folder.selectedPaths()) }
            BarButton { objectName: "barDuplicate"; visible: !page.isTrash; width: parent.width / 4; text: "Duplicate"; iconName: "plus"; enabled: page.selectedCount > 0 && !page.isTrash
                onClicked: { if (page.result(FilesBackend.duplicate(folder.selectedPaths()))) page.setSelecting(false) } }
            BarButton { objectName: "barDelete"; width: parent.width / (page.isTrash ? 2 : 4); text: "Delete"; iconName: "trash"; destructive: true; enabled: page.selectedCount > 0
                onClicked: page.askDelete(folder.selectedPaths()) }
        }
    }

    Toast { id: toast; objectName: "toast"; bottomOffset: page.barInset + 24; onAction: page.undoDelete() }

    // ---- overlays (declared here, they lift themselves into the window overlay) ---------------
    // More menu (4.3): Select, New Folder; Icons / List; Name / Kind / Date / Size (the current key
    // carries an up/down arrow, choosing it again flips the order); Show All Extensions, Show Hidden Files.
    property var moreRows: []
    function buildMoreRows() {
        const rows = []
        const sortIcon = FilesBackend.ascending ? "arrow-up" : "arrow-down"
        rows.push({ key: "select", text: "Select" })
        if (isTrash) {
            rows.push({ key: "recoverAll", text: "Recover All", icon: "arrow-up" })
            rows.push({ key: "deleteAll", text: "Delete All", icon: "trash", destructive: true })
        } else {
            rows.push({ key: "newFolder", text: "New Folder", icon: "plus" })
        }
        rows.push(iconView ? { key: "icons", text: "Icons", icon: "check" } : { key: "icons", text: "Icons" })
        rows.push(!iconView ? { key: "list", text: "List", icon: "check" } : { key: "list", text: "List" })
        for (const k of [["name", "Name"], ["kind", "Kind"], ["date", "Date"], ["size", "Size"]])
            rows.push(FilesBackend.sortKey === k[0] ? { key: "sort-" + k[0], text: k[1], icon: sortIcon } : { key: "sort-" + k[0], text: k[1] })
        rows.push(FilesBackend.showExtensions ? { key: "extensions", text: "Show All Extensions", icon: "check" }
                                              : { key: "extensions", text: "Show All Extensions" })
        rows.push(FilesBackend.showHidden ? { key: "hidden", text: "Show Hidden Files", icon: "check" }
                                          : { key: "hidden", text: "Show Hidden Files" })
        return rows
    }
    function moreAction(key) {
        if (key === "select") setSelecting(true)
        else if (key === "newFolder") newFolder()
        else if (key === "recoverAll") { if (result(FilesBackend.recoverAll())) KitHaptics.notification(KitHaptics.Success) }
        else if (key === "deleteAll") deleteAllSheet.present()
        else if (key === "icons") FilesBackend.viewMode = "icons"
        else if (key === "list") FilesBackend.viewMode = "list"
        else if (key.indexOf("sort-") === 0) {
            const k = key.slice(5)
            if (FilesBackend.sortKey === k)
                FilesBackend.ascending = !FilesBackend.ascending
            else
                FilesBackend.sortKey = k
        }
        else if (key === "extensions") FilesBackend.showExtensions = !FilesBackend.showExtensions
        else if (key === "hidden") FilesBackend.showHidden = !FilesBackend.showHidden
    }
    ContextMenu {
        id: moreMenu
        objectName: "moreMenu"
        anchors.fill: parent
        onTriggered: (i) => page.moreAction(page.moreRows[i].key)
    }
    ActionSheet {
        id: deleteAllSheet
        objectName: "deleteAllSheet"
        anchors.fill: parent
        title: "Delete All Items?"
        message: "This can’t be undone."
        actions: [{ text: "Delete All", destructive: true }]
        onTriggered: (i) => { if (page.result(FilesBackend.emptyTrash())) KitHaptics.notification(KitHaptics.Success) }
    }
    ContextMenu {
        id: itemMenu
        objectName: "itemMenu"
        anchors.fill: parent
        property var keys: []
        property int index: -1
        onTriggered: (i) => page.menuAction(keys[i])
    }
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
