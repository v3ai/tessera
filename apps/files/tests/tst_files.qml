import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Files

// UI behaviour of Files on the mock tree (TESSERA_MOCK=1): navigation, search, selection,
// rename, move through the destination sheet, delete with confirmation, preview, views.
TestCase {
    id: tc
    name: "Files"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { BrowsePage { } }
        }
    }
    Component {
        id: recentsComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RecentsPage { } }
        }
    }

    Component { id: folderPageComp; FolderPage { } }
    Component { id: mainComp; FilesApp { width: 393; height: 807 } }

    function find(item, name) {
        if (item.objectName === name)
            return item
        if (item.currentPage)                      // a NavigationStack: look at the page on top
            item = item.currentPage
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function findAll(item, name, out) {
        if (item.currentPage)
            item = item.currentPage
        out = out || []
        if (item.objectName === name)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], name, out)
        return out
    }
    function rowsOf(root) {
        const list = find(root, "folderList")
        const rows = findAll(list.contentItem, "fileRow")
        rows.sort((a, b) => a.mapToItem(list.contentItem, 0, 0).y - b.mapToItem(list.contentItem, 0, 0).y)
        return rows
    }
    function rowNamed(root, name) {
        return rowsOf(root).find(r => r.model.name === name)
    }
    function names(root) {
        return rowsOf(root).map(r => r.model.name)
    }
    function settle(stack) {
        tryCompare(stack, "progress", 1, 3000)
        wait(300)
    }
    function openFolderPage(path) {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(200)
        nav.push(folderPageComp, { "path": path })
        settle(nav)
        return nav
    }

    function init() {
        FilesBackend.viewMode = "list"
        FilesBackend.sortKey = "name"
        FilesBackend.ascending = true
        FilesBackend.showHidden = false
        FilesBackend.showExtensions = false
    }
    function cleanup() {
        FilesBackend.ascending = true
    }

    function test_browseListsLocationsAndOpensTheHome() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)
        verify(find(nav, "locPhone"))
        verify(find(nav, "locExternal"), "mock SD card is listed")
        verify(find(nav, "locTrash"))
        verify(find(nav, "place_downloads"))
        verify(find(nav, "place_pictures"))
        verify(find(nav, "favorite"), "mock favourites")
        verify(!find(nav, "tag_red"), "no placeholder tags until they exist")
        mouseClick(find(nav, "locPhone"))
        compare(nav.depth, 2)
        settle(nav)
        compare(nav.currentPage.title, "On This Phone")
        compare(names(nav), ["Documents", "Downloads", "Music", "Pictures", "Videos"])
    }

    function test_folderRowPushesAndBackPops() {
        const nav = openFolderPage(FilesBackend.home)
        mouseClick(rowNamed(nav, "Documents"))
        compare(nav.depth, 3)
        settle(nav)
        compare(nav.currentPage.title, "Documents")
        verify(rowNamed(nav, "Projects"))
        nav.pop()
        tryCompare(nav, "depth", 2, 3000)
    }

    function test_searchFiltersRecursively() {
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        verify(names(nav).indexOf("Trip plan.txt") >= 0)
        const search = find(nav, "searchField")
        verify(search)
        search.textEdited("seeds")                    // only inside Projects/Garden
        search.text = "seeds"
        wait(200)
        compare(names(nav), ["seeds.csv"])
        verify(rowNamed(nav, "seeds.csv").model.detail.indexOf("Garden") >= 0, "shows where it was found")
        search.textEdited("zzzz")
        wait(200)
        compare(names(nav).length, 0)
        verify(find(nav, "emptyState").visible)
        search.textEdited("")
        wait(200)
        verify(names(nav).length > 3)
    }

    function test_selectionAndDeleteWithConfirmation() {
        FilesBackend.makeFolder(FilesBackend.home + "/Downloads", "Scratch")
        const nav = openFolderPage(FilesBackend.home + "/Downloads/Scratch")
        const page = nav.currentPage
        FilesBackend.makeFolder(page.path, "One")
        FilesBackend.makeFolder(page.path, "Two")
        FilesBackend.makeFolder(page.path, "Three")
        page.result("")
        wait(200)
        compare(names(nav), ["One", "Three", "Two"])

        mouseClick(find(nav, "moreButton"))
        wait(500)
        const menu = find(page, "moreMenu")
        verify(menu.presented)
        mouseClick(find(menu, "menuItem0"))           // Select
        tryCompare(page, "selecting", true, 2000)
        compare(page.title, "Select Items")
        wait(500)                                      // the menu fades out
        mouseClick(rowNamed(nav, "One"))
        mouseClick(rowNamed(nav, "Two"))
        compare(page.selectedCount, 2)
        compare(page.title, "2 Selected")
        compare(nav.depth, 2, "selecting does not navigate")
        mouseClick(rowNamed(nav, "Two"))
        compare(page.selectedCount, 1)
        mouseClick(rowNamed(nav, "Three"))
        wait(400)

        mouseClick(find(nav, "barDelete"))
        const sheet = find(page, "deleteSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(500)
        mouseClick(find(sheet, "action0"))
        tryCompare(page, "selecting", false, 3000)
        wait(300)
        compare(names(nav), ["Two"])
        verify(!FilesBackend.exists(page.path + "/One"))
        verify(FilesBackend.exists(page.path + "/Two"))
        verify(FilesBackend.exists(FilesBackend.trashPath + "/One"), "went to the (mock) trash")
    }

    function test_renameThroughTheSheet() {
        FilesBackend.makeFolder(FilesBackend.home + "/Downloads", "RenameMe")
        const nav = openFolderPage(FilesBackend.home + "/Downloads")
        const page = nav.currentPage
        page.askRename(FilesBackend.home + "/Downloads/RenameMe")
        const sheet = find(page, "nameSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(500)
        compare(sheet.text, "RenameMe")
        sheet.text = "Renamed"
        mouseClick(find(sheet, "nameDone"))
        wait(400)
        verify(FilesBackend.exists(FilesBackend.home + "/Downloads/Renamed"))
        verify(!FilesBackend.exists(FilesBackend.home + "/Downloads/RenameMe"))
        verify(rowNamed(nav, "Renamed"))
        // A clash is reported, nothing changes.
        page.askRename(FilesBackend.home + "/Downloads/Renamed")
        tryCompare(sheet, "presented", true, 2000)
        wait(500)
        sheet.text = "setup-guide.pdf"
        mouseClick(find(sheet, "nameDone"))
        wait(400)
        verify(find(page, "errorAlert").presented)
        verify(FilesBackend.exists(FilesBackend.home + "/Downloads/Renamed"))
    }

    function test_newFolderThroughTheMenu() {
        const nav = openFolderPage(FilesBackend.home + "/Videos")
        const page = nav.currentPage
        // "untitled folder" is created at once and its name opens for editing in place.
        mouseClick(find(nav, "moreButton"))
        const menu = find(page, "moreMenu")
        tryVerify(() => menu.presented)
        wait(300)
        compare(page.moreRows[1].key, "newFolder")
        mouseClick(find(menu, "menuItem1"))
        tryVerify(() => FilesBackend.exists(FilesBackend.home + "/Videos/untitled folder"))
        compare(page.renamingPath, FilesBackend.home + "/Videos/untitled folder")
        const input = find(rowNamed(nav, "untitled folder"), "renameInput")
        verify(input)
        tryVerify(() => input.activeFocus)
        input.selectAll()
        for (const c of "Holiday")
            keyClick(c)
        keyClick(Qt.Key_Return)
        wait(300)
        compare(page.renamingPath, "")
        verify(rowNamed(nav, "Holiday"))
        verify(rowNamed(nav, "Holiday").model.isDir)
        // With "untitled folder" taken, the next one is "untitled folder 2".
        FilesBackend.makeFolder(page.path, "untitled folder")
        page.newFolder()
        verify(FilesBackend.exists(FilesBackend.home + "/Videos/untitled folder 2"))
        page.cancelRename()
    }

    function test_inlineRenameRefusesClashesAndSlashes() {
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        const page = nav.currentPage
        const p = FilesBackend.home + "/Documents/Reading list.md"
        page.beginRename(p)
        wait(200)
        const input = find(rowNamed(nav, "Reading list.md"), "renameInput")
        tryVerify(() => input.activeFocus)
        compare(input.selectedText, "Reading list")           // the extension is not selected
        input.selectAll()
        for (const c of "Trip plan.txt")
            keyClick(c)
        keyClick(Qt.Key_Return)
        const err = find(rowNamed(nav, "Reading list.md"), "renameError")
        tryVerify(() => err.visible)
        compare(err.text, "A file with this name already exists.")
        compare(page.renamingPath, p)                          // still editing
        input.selectAll()
        keyClick("a"); keyClick("/"); keyClick("b")
        keyClick(Qt.Key_Return)
        compare(page.renameErrorText, "Names can’t contain “/”.")
        keyClick(Qt.Key_Escape)
        compare(page.renamingPath, "")
        verify(FilesBackend.exists(p))
    }

    function test_deleteMovesToTrashWithUndo() {
        const nav = openFolderPage(FilesBackend.home + "/Videos")
        const page = nav.currentPage
        const p = FilesBackend.home + "/Videos/clip.mp4"
        page.deleteItems([p])
        verify(!FilesBackend.exists(p))
        verify(!find(page, "deleteSheet").presented)          // a single item: no confirmation
        const toast = find(page, "toast")
        tryVerify(() => toast.shown)
        compare(find(toast, "toastText").text, "Moved “clip.mp4” to the Trash")
        wait(300)
        mouseClick(find(toast, "undoButton"))
        tryVerify(() => FilesBackend.exists(p))
        tryVerify(() => rowNamed(nav, "clip.mp4"))
    }

    function test_folderFooterAndExtensions() {
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        const page = nav.currentPage
        const footer = find(find(nav, "folderList"), "folderFooter")
        verify(footer)
        compare(footer.text, "7 items, 41.8 GB available")
        FilesBackend.viewMode = "icons"
        wait(200)
        const label = () => findAll(find(nav, "folderGrid").contentItem, "fileCell")
            .find(c => c.model.name === "Trip plan.txt")
        compare(find(label(), "cellName").text, "Trip plan")
        mouseClick(find(nav, "moreButton"))
        const menu = find(page, "moreMenu")
        tryVerify(() => menu.presented)
        wait(300)
        compare(page.moreRows.map(r => r.key), ["select", "newFolder", "icons", "list", "sort-name", "sort-kind", "sort-date",
                                               "sort-size", "extensions", "hidden"])
        compare(page.moreRows[2].icon, "check")                // Icons is current
        compare(page.moreRows[4].icon, "arrow-up")             // Name, ascending
        mouseClick(find(menu, "menuItem8"))                    // Show All Extensions
        tryCompare(FilesBackend, "showExtensions", true)
        compare(find(label(), "cellName").text, "Trip plan.txt")
        page.moreAction("sort-name")                           // the current key again flips the order
        compare(FilesBackend.ascending, false)
        FilesBackend.viewMode = "list"
    }

    function test_trashShowsDaysLeftAndRecovers() {
        const nav = openFolderPage(FilesBackend.trashPath)
        const page = nav.currentPage
        compare(page.title, "Recently Deleted")
        const row = rowNamed(nav, "sketch.txt")
        verify(row)
        compare(find(row, "rowSubtitle") ? find(row, "rowSubtitle").text : page.trashSubtitle(row.model.path, ""), "3 days")
        compare(find(find(nav, "folderList"), "folderFooter").text, "Items are deleted permanently after 30 days.")
        page.recover([row.model.path])
        // The folder it came from no longer existed: it is recreated.
        verify(FilesBackend.exists(FilesBackend.home + "/Documents/Projects/Shed/sketch.txt"))
        verify(!rowNamed(nav, "sketch.txt"))
    }

    function test_destinationPickerNewFolder() {
        const nav = openFolderPage(FilesBackend.home + "/Downloads")
        const page = nav.currentPage
        page.askDestination("copy", [FilesBackend.home + "/Downloads/firmware-notes.txt"])
        const sheet = find(page, "destinationSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(600)
        const btn = find(sheet, "destNewFolder")
        verify(btn)
        mouseClick(btn)
        const name = find(page, "nameSheet")
        tryCompare(name, "presented", true, 2000)
        name.text = "Fresh"
        name.submitted("Fresh")
        tryCompare(sheet, "cwd", FilesBackend.home + "/Downloads/Fresh", 2000)
        verify(FilesBackend.exists(FilesBackend.home + "/Downloads/Fresh"))
        sheet.dismiss()
        wait(400)
    }

    function test_moveThroughTheDestinationPicker() {
        FilesBackend.makeFolder(FilesBackend.home + "/Downloads", "Target")
        const src = FilesBackend.home + "/Downloads/firmware-notes.txt"
        const nav = openFolderPage(FilesBackend.home + "/Downloads")
        const page = nav.currentPage
        verify(rowNamed(nav, "firmware-notes.txt"))
        page.askDestination("move", [src])
        const sheet = find(page, "destinationSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(600)
        compare(sheet.cwd, FilesBackend.home + "/Downloads")
        compare(sheet.title, "Downloads")
        const target = findAll(find(sheet, "destList").contentItem, "destRow").find(r => r.model.name === "Target")
        verify(target)
        mouseClick(target)
        compare(sheet.cwd, FilesBackend.home + "/Downloads/Target")
        compare(find(sheet, "destConfirm").text, "Move Here")
        mouseClick(find(sheet, "destConfirm"))
        wait(500)
        verify(FilesBackend.exists(FilesBackend.home + "/Downloads/Target/firmware-notes.txt"))
        verify(!FilesBackend.exists(src))
        verify(!rowNamed(nav, "firmware-notes.txt"))

        // The sheet can go up to the locations (phone and SD card) and cannot choose the root.
        page.askDestination("copy", [FilesBackend.home + "/Downloads/Target"])
        tryCompare(sheet, "presented", true, 2000)
        wait(600)
        sheet.cwd = ""
        compare(find(sheet, "destConfirm").enabled, false)
        sheet.cwd = FilesBackend.home + "/Downloads/Target"
        compare(find(sheet, "destConfirm").enabled, false, "cannot copy a folder into itself")
        sheet.up()
        compare(sheet.cwd, FilesBackend.home + "/Downloads")
        sheet.dismiss()
    }

    function test_textFilePreviews() {
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        mouseClick(rowNamed(nav, "Trip plan.txt"))
        compare(nav.depth, 3)
        settle(nav)
        const page = nav.currentPage
        compare(page.objectName, "previewPage")
        compare(page.mode, "text")
        verify(find(page, "previewText").text.indexOf("Coast trip") === 0)
        verify(FilesBackend.recents()[0].path.endsWith("Trip plan.txt"))
        mouseClick(find(nav, "navBack"))
        tryCompare(nav, "depth", 2, 3000)
    }

    function test_imageOpensTheViewer() {
        const nav = openFolderPage(FilesBackend.home + "/Pictures")
        mouseClick(rowNamed(nav, "Sunset.png"))
        settle(nav)
        const page = nav.currentPage
        compare(page.mode, "image")
        const img = find(page, "previewImage")
        verify(img)
        tryCompare(img, "status", 1, 3000)   // Image.Ready
        compare(img.scale, 1)
    }

    function test_unknownFilesGoToTheOpener() {
        const nav = openFolderPage(FilesBackend.home + "/Downloads")
        const depth = nav.depth
        mouseClick(rowNamed(nav, "episode-12.mp3"))
        compare(nav.depth, depth, "no preview page for audio")
        compare(FilesBackend.lastOpened, FilesBackend.home + "/Downloads/episode-12.mp3")
        verify(find(nav.currentPage, "toastText").text !== "")
    }

    function localPath(url) { return decodeURIComponent(url.toString().replace(/^file:\/\//, "")) }

    // Built with QtPdf the app renders the pages itself; without it the external renderer does
    // (a fake pdftoppm here that always writes three pages).
    function test_pdfPreviewShowsRenderedPages() {
        const before = FilesBackend.pdfRenderer
        FilesBackend.pdfRenderer = localPath(Qt.resolvedUrl("fake-pdftoppm.sh"))
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        mouseClick(rowNamed(nav, "Handbook.pdf"))
        compare(nav.depth, 3)
        settle(nav)
        const page = nav.currentPage
        compare(page.objectName, "previewPage")
        tryCompare(page, "mode", "pdf", 10000)
        if (FilesBackend.pdfBuiltIn) {
            verify(page.pdfCount > 0)
            compare(page.pdfCount, FilesBackend.pdfPageCount(FilesBackend.home + "/Documents/Handbook.pdf"))
        } else {
            compare(page.pdfCount, 3)
        }
        const view = find(page, "pdfView")
        verify(view.visible)
        tryVerify(() => findAll(view.contentItem, "pdfPageImage").filter(i => i.status === Image.Ready).length > 0, 5000)
        verify(!find(page, "previewCard").visible)
        FilesBackend.pdfRenderer = before
    }

    function test_pdfWithoutRendererOffersOpenWith() {
        if (FilesBackend.pdfBuiltIn)
            skip("built with QtPdf: PDFs always render in the app (Open With is in the page menu, test_openWithLaunchesTheChosenApp)")
        const before = FilesBackend.pdfRenderer
        FilesBackend.pdfRenderer = ""
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        mouseClick(rowNamed(nav, "Invoice March.pdf"))
        compare(nav.depth, 3, "a PDF never silently goes nowhere")
        settle(nav)
        const page = nav.currentPage
        compare(page.mode, "card")
        verify(find(page, "previewCard").visible)
        const open = find(page, "openButton")
        verify(open.visible)
        mouseClick(open)
        // "Open With…" lists the apps for the type; "Other App…" is the system default.
        const sheet = find(page, "openWithSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(300)
        const other = find(sheet, "openWithDefault")
        verify(other)
        mouseClick(other)
        compare(FilesBackend.lastOpened, FilesBackend.home + "/Documents/Invoice March.pdf")
        tryCompare(sheet, "presented", false, 3000)
        FilesBackend.pdfRenderer = before
    }

    // ---- Open With: installed desktop apps for the file's MIME type (mock apps in mock mode)

    function test_openWithListsAppsForTheType() {
        const pdf = DesktopApps.appsFor(FilesBackend.home + "/Documents/Handbook.pdf").map(a => a.name)
        compare(pdf, ["Document Viewer", "Print"], "the default app first, then by name")
        compare(DesktopApps.appsFor(FilesBackend.home + "/Documents/Handbook.pdf")[0].isDefault, true)
        // text/markdown has its own app list entry and inherits text/plain's.
        verify(DesktopApps.appsFor(FilesBackend.home + "/Documents/Reading list.md").map(a => a.name).indexOf("Text Editor") >= 0)
        // An AppImage is a program: no app opens it (installing is a separate row).
        compare(DesktopApps.appsFor(FilesBackend.home + "/Downloads/Trail Maps.AppImage").map(a => a.name), [])
    }

    function test_openWithLaunchesTheChosenApp() {
        const before = FilesBackend.pdfRenderer
        FilesBackend.pdfRenderer = ""
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        mouseClick(rowNamed(nav, "Invoice March.pdf"))
        settle(nav)
        const page = nav.currentPage
        if (FilesBackend.pdfBuiltIn) {
            // The PDF renders in the app: "Open With…" is the second item of the page menu.
            compare(page.mode, "pdf")
            mouseClick(find(nav, "previewMore"))
            const menu = find(page, "previewMenu")
            tryVerify(() => menu.presented, 2000)
            wait(300)
            mouseClick(find(menu, "menuItem1"))
        } else {
            mouseClick(find(page, "openButton"))
        }
        const sheet = find(page, "openWithSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(300)
        const first = find(sheet, "openWithApp0")
        verify(first)
        compare(first.title, "Document Viewer")
        compare(first.value, "Default")
        verify(find(sheet, "openWithApp1"))
        const file = FilesBackend.home + "/Documents/Invoice March.pdf"
        mouseClick(first)
        compare(DesktopApps.lastLaunch, "org.example.DocumentViewer|document-viewer " + FilesBackend.fileUrl(file).toString())
        tryCompare(sheet, "presented", false, 3000)
        tryVerify(() => find(page, "toastText").text === "Opening in Document Viewer")
        FilesBackend.pdfRenderer = before
    }

    function test_imageToolbarOpenWith() {
        const nav = openFolderPage(FilesBackend.home + "/Pictures")
        mouseClick(rowNamed(nav, "Sunset.png"))
        settle(nav)
        const page = nav.currentPage
        mouseClick(find(page, "previewShare"))
        const sheet = find(page, "openWithSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(300)
        compare(sheet.apps.map(a => a.name), ["Image Viewer", "Print"])
        mouseClick(find(sheet, "openWithCancel"))
        tryCompare(sheet, "presented", false, 3000)
    }

    // ---- AppImages

    function openAppImage(name) {
        const nav = openFolderPage(FilesBackend.home + "/Downloads")
        const depth = nav.depth
        mouseClick(rowNamed(nav, name || "Trail Maps.AppImage"))
        compare(nav.depth, depth + 1, "an AppImage opens the preview card, not xdg-open")
        settle(nav)
        const page = nav.currentPage
        compare(page.mode, "card")
        verify(page.isAppImage)
        return page
    }
    // A copy of the sample AppImage under another name (deleted again by the caller).
    function copyAppImage(name) {
        const dir = FilesBackend.home + "/Downloads"
        compare(FilesBackend.duplicate([dir + "/Trail Maps.AppImage"]), "")
        compare(FilesBackend.rename(dir + "/Trail Maps copy.AppImage", name), "")
        return dir + "/" + name
    }
    function dropFile(path) {
        // A new file (modified "now") would lead Recents in later tests.
        FilesBackend.deletePermanently([path])
        FilesBackend.removeRecent(path)
    }

    function test_appImageInstallShowsProgressThenResult() {
        const page = openAppImage()
        const button = find(page, "installAppButton")
        compare(button.text, "Install App")
        verify(button.visible)
        verify(button.enabled)
        verify(!find(page, "installStatus").visible)
        mouseClick(button)
        tryCompare(AppImageApps, "installing", true, 1000)
        verify(find(page, "installProgress").visible)
        verify(!button.visible)
        tryCompare(AppImageApps, "installing", false, 5000)
        compare(page.installResult, "installed")
        verify(!find(page, "installProgress").visible)
        compare(find(page, "installStatus").text, "Trail Maps is on your Home Screen.")
        compare(button.text, "Installed")
        verify(!button.enabled)
        tryVerify(() => find(page, "toastText").text === "Trail Maps is on your Home Screen.")
    }

    function test_appImageInstallFromTheOpenWithSheet() {
        const page = openAppImage()
        mouseClick(find(page, "openButton"))
        const sheet = find(page, "openWithSheet")
        tryCompare(sheet, "presented", true, 2000)
        wait(300)
        const row = find(sheet, "openWithInstallApp")
        verify(row.visible)
        verify(row.enabled)
        mouseClick(row)
        tryCompare(AppImageApps, "installing", true, 1000)
        tryCompare(sheet, "presented", false, 3000)
        tryCompare(page, "installResult", "installed", 5000)
    }

    function test_appImageInstallFailureIsShown() {
        const path = copyAppImage("Broken Maps.AppImage")
        try {
            const page = openAppImage("Broken Maps.AppImage")
            mouseClick(find(page, "installAppButton"))
            tryCompare(page, "installResult", "failed", 5000)
            const status = find(page, "installStatus")
            compare(status.text, "This AppImage is damaged (no file system after its runtime).")
            compare(status.color, KitTheme.red)
            verify(find(page, "installAppButton").enabled, "a failed install can be tried again")
            tryVerify(() => find(page, "toastText").text.indexOf("Not installed: This AppImage is damaged") === 0)
        } finally {
            dropFile(path)
        }
    }

    // The music player's release AppImage is built for PCs: the card says so before any install.
    function test_appImageForAnotherComputerSaysSo() {
        const path = copyAppImage("Maps-x86_64.AppImage")
        try {
            const page = openAppImage("Maps-x86_64.AppImage")
            const button = find(page, "installAppButton")
            verify(!button.enabled)
            const status = find(page, "installStatus")
            verify(status.visible)
            verify(status.text.indexOf("built for x86-64 PCs") >= 0, status.text)
            mouseClick(button)
            verify(!AppImageApps.installing)
            // The sheet offers the row, disabled, with the reason underneath.
            mouseClick(find(page, "openButton"))
            const sheet = find(page, "openWithSheet")
            tryCompare(sheet, "presented", true, 2000)
            wait(300)
            verify(!find(sheet, "openWithInstallApp").enabled)
            mouseClick(find(sheet, "openWithCancel"))
            tryCompare(sheet, "presented", false, 3000)
        } finally {
            dropFile(path)
        }
    }

    function test_iconViewAndSort() {
        const nav = openFolderPage(FilesBackend.home + "/Pictures")
        const page = nav.currentPage
        verify(find(nav, "folderList").visible)
        FilesBackend.viewMode = "icons"
        wait(200)
        verify(find(nav, "folderGrid").visible)
        verify(!find(nav, "folderList").visible)
        compare(page.flickable, find(nav, "folderGrid"))
        const cells = findAll(find(nav, "folderGrid").contentItem, "fileCell")
        verify(cells.length >= 5)
        FilesBackend.viewMode = "list"
        FilesBackend.sortKey = "size"
        FilesBackend.ascending = false
        wait(200)
        const n = names(nav)
        compare(n[0], "Screenshots", "folders first")
        verify(n.length >= 5)
        FilesBackend.showHidden = true
        FilesBackend.showHidden = false
    }

    function test_contextMenuHasTheDocumentedActions() {
        const nav = openFolderPage(FilesBackend.home + "/Documents")
        const page = nav.currentPage
        const row = rowNamed(nav, "Reading list.md")
        page.showMenu(row, 20, 20, row.index)
        const menu = find(page, "itemMenu")
        wait(500)
        verify(menu.presented)
        compare(menu.keys, ["open", "rename", "duplicate", "compress", "copy", "move", "favorite", "info", "select", "delete"])
        mouseClick(find(menu, "menuItem7"))           // Get Info
        const info = find(page, "infoSheet")
        tryCompare(info, "presented", true, 2000)
        compare(info.info.name, "Reading list.md")
        compare(find(info, "infoKind").value, "Text document")
        info.dismiss()
    }

    function test_previewSwipesHidesChromeAndDragsDownToDismiss() {
        FilesBackend.ascending = false                 // Sunset, Harbour, Forest, Dunes
        const nav = openFolderPage(FilesBackend.home + "/Pictures")
        mouseClick(rowNamed(nav, "Sunset.png"))
        settle(nav)
        const page = nav.currentPage
        compare(page.objectName, "previewPage")
        verify(page.zooming, "opened from its thumbnail")
        tryVerify(() => page.zoom > 0.98, 3000)
        tryCompare(find(page, "previewImage"), "status", 1, 3000)
        compare(page.siblings.map(p => FilesBackend.baseName(p)), ["Sunset.png", "Harbour.png", "Forest.png", "Dunes.png"])

        // Swipe left: the next image of the folder in its sort order.
        mousePress(page, 330, 420)
        for (let x = 310; x >= 60; x -= 50)
            mouseMove(page, x, 422)
        mouseRelease(page, 60, 422)
        tryVerify(() => page.path.endsWith("Harbour.png"), 2000)
        tryVerify(() => Math.abs(page.swipeX) < 1, 3000)
        // At the first image a right swipe only rubber-bands back.
        page.path = page.siblings[0]
        mousePress(page, 60, 420)
        for (let x = 100; x <= 330; x += 50)
            mouseMove(page, x, 422)
        mouseRelease(page, 330, 422)
        tryVerify(() => Math.abs(page.swipeX) < 1, 3000)
        verify(page.path.endsWith("Sunset.png"))

        // A tap hides the chrome on black, another brings it back.
        mouseClick(page, 196, 420)
        tryCompare(page, "chromeHidden", true, 1000)
        tryVerify(() => page.chromeOpacity < 0.02, 2000)
        compare(String(find(page, "viewerBackground").color), "#000000")
        tryVerify(() => !find(page, "previewToolbar").visible, 2000)
        mouseClick(page, 196, 420)
        tryCompare(page, "chromeHidden", false, 1000)

        // Dragging down 200 pt and letting go closes the preview.
        mousePress(page, 196, 300)
        for (let y = 320; y <= 500; y += 30)
            mouseMove(page, 197, y)
        mouseMove(page, 197, 500)
        verify(page.dragDown > 150)
        mouseRelease(page, 197, 500)
        tryCompare(nav, "depth", 2, 4000)
    }

    function test_searchTabFindsFilesEverywhere() {
        FilesBackend.clearRecentSearches()
        const win = createTemporaryObject(mainComp, tc)
        verify(win)
        wait(300)
        mouseClick(find(find(win, "tabBar"), "tab2"))
        compare(win.tab, 2)
        const stack = find(win, "searchStack")
        const page = stack.currentPage
        verify(find(page, "suggested").visible)
        const field = find(page, "searchField")
        mouseClick(field)
        for (const c of "trip")
            keyClick(c)
        tryCompare(page, "query", "trip", 1000)
        wait(100)
        const rows = findAll(page, "searchResult")
        const hit = rows.find(r => r.title === "Trip plan.txt")
        verify(hit, "found " + rows.map(r => r.title))
        compare(hit.subtitle, "Documents")
        compare(rows[0].title, "Trip plan.txt", "a name starting with the query comes first")
        mouseClick(hit)
        tryCompare(stack, "depth", 2, 3000)
        compare(FilesBackend.recentSearches[0], "trip")
        stack.pop()
        tryCompare(stack, "depth", 1, 3000)

        // A kind token alone lists files of that kind from every location.
        page.setQuery("")
        page.setToken("images")
        wait(100)
        verify(find(page, "searchToken").visible)
        const images = page.results
        verify(images.length >= 6)
        verify(images.every(r => r.kind === "image"))
        verify(images.some(r => r.detail === "DCIM"), "the SD card is searched too")
        mouseClick(find(page, "removeToken"))
        compare(page.token, "")
        verify(find(page, "recentSearch-trip"))
        FilesBackend.clearRecentSearches()
    }

    function test_recentsAreGroupedByDayWithoutFolders() {
        const nav = createTemporaryObject(recentsComp, tc)
        verify(nav)
        wait(250)
        const page = nav.currentPage
        compare(page.groupTitles[0], "Today")
        verify(page.groupTitles.indexOf("Previous 7 Days") > 0)
        verify(page.groupTitles.indexOf("Previous 30 Days") > page.groupTitles.indexOf("Previous 7 Days"))
        verify(page.items.every(it => it.isDir === false))
        // Modified lately in a standard folder without having been opened: listed.
        verify(page.items.some(it => it.name === "firmware-notes.txt"))
        verify(!page.items.some(it => it.name === "mixtape.ogg"))       // 60 days old
        compare(findAll(nav, "recentGroup").length, page.groups.length)
    }

    function test_recentsTabShowsOpenedFilesAndFavoritesToggle() {
        const nav = createTemporaryObject(recentsComp, tc)
        verify(nav)
        wait(250)
        verify(find(nav, "recentRow"))
        const before = nav.currentPage.items.length
        verify(before >= 4)
        compare(findAll(nav, "recentRow").length, before)
        const p = FilesBackend.home + "/Documents/Reading list.md"
        FilesBackend.setFavorite(p, true)
        verify(FilesBackend.isFavorite(p))
        FilesBackend.setFavorite(p, false)
        verify(!FilesBackend.isFavorite(p))
        FilesBackend.removeRecent(p)
        compare(nav.currentPage.items.length, before - 1)
        tryVerify(() => findAll(nav, "recentRow").filter(r => r.visible).length === before - 1, 2000)
    }

    function test_mainWindowKeepsTheTabBarInFolders() {
        const win = createTemporaryObject(mainComp, tc)
        verify(win)
        wait(300)
        const bar = find(win, "tabBar")
        verify(bar)
        compare(win.tab, 1)
        mouseClick(find(bar, "tab0"))
        compare(win.tab, 0)
        mouseClick(find(bar, "tab1"))
        compare(win.tab, 1)
        const stack = find(win, "browseStack")
        mouseClick(find(stack, "place_documents"))
        tryCompare(stack, "depth", 2, 3000)
        settle(stack)
        // The bar stays docked in pushed folders and the folder leaves room for it.
        verify(bar.visible)
        compare(bar.y, win.height - bar.height)
        const folderPage = stack.currentPage
        compare(folderPage.bottomInset, win.tabsHeight)
        compare(find(folderPage, "folderList").bottomPadding, win.tabsHeight + KitTheme.spacing.l)
        // Selection mode: the selection toolbar takes the bar's place.
        folderPage.setSelecting(true)
        tryVerify(() => !bar.visible, 3000)
        folderPage.setSelecting(false)
        tryCompare(bar, "y", win.height - bar.height, 3000)
        // The preview is full screen.
        mouseClick(rowNamed(stack, "Trip plan.txt"))
        tryCompare(stack, "depth", 3, 3000)
        tryVerify(() => !bar.visible, 3000)
        stack.pop()
        tryCompare(bar, "y", win.height - bar.height, 3000)
        // Tapping the current tab pops to its root.
        mouseClick(find(bar, "tab1"))
        tryCompare(stack, "depth", 1, 3000)
    }
}
