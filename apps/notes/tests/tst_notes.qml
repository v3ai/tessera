import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Notes

// UI behaviour of Notes on the deterministic mock data (8 notes + 1 deleted, frozen clock).
TestCase {
    id: tc
    name: "Notes"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { FoldersPage { } }
        }
    }

    function init() {
        NoteStore.resetMock()
        NoteStore.searchText = ""
    }

    function kids(item) {
        let out = []
        if (item.contentItem)
            out = out.concat(Array.from(item.contentItem.children))
        return out.concat(Array.from(item.children))
    }
    function findAll(item, name, out) {
        out = out || []
        if (item.objectName === name && out.indexOf(item) < 0)
            out.push(item)
        for (const c of kids(item))
            findAll(c, name, out)
        return out
    }
    function findChild(item, name) {
        const all = findAll(item, name)
        return all.length > 0 ? all[0] : null
    }
    function typeText(s) {
        for (const ch of s)
            keyClick(ch)
    }
    function newStack() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)
        return nav
    }
    function openFolder(nav, id) {
        const d = nav.depth
        mouseClick(findChild(nav, "folderRow_" + id))
        tryCompare(nav, "depth", d + 1, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function swipeFor(page, title) {
        for (const s of findAll(page, "noteSwipe"))
            if (s.model.title === title)
                return s
        return null
    }
    function openEditorNew(nav) {
        mouseClick(findChild(nav, "composeButton"))
        tryCompare(nav, "depth", 2, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }
    function back(nav) {
        nav.pop()
        tryCompare(nav, "depth", nav.depth - 1, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(100)
    }

    // ------------------------------------------------------------ folders
    function test_foldersShowCounts() {
        const nav = newStack()
        compare(findChild(nav, "folderRow_all").value, "8")
        compare(findChild(nav, "folderRow_home").value, "3")
        compare(findChild(nav, "folderRow_work").value, "2")
        compare(findChild(nav, "folderRow_trash").value, "1")
    }

    function test_newFolderSheetCreatesAFolder() {
        const nav = newStack()
        mouseClick(findChild(nav, "newFolderButton"))
        const sheet = findChild(nav, "folderNameSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(500)
        const field = findChild(sheet, "nameField")
        verify(field)
        field.forceActiveFocus()
        typeText("Recipes")
        compare(field.text, "Recipes")
        mouseClick(findChild(sheet, "nameSave"))
        tryVerify(() => NoteStore.folders.length === 7, 2000)
        compare(NoteStore.folders[5].name, "Recipes")
        tryVerify(() => findChild(nav, "folderRow_" + NoteStore.folders[5].id) !== null, 2000)
    }

    function test_deleteFolderMovesItsNotesToTrash() {
        const nav = newStack()
        const sw = findChild(nav, "folderSwipe_work")
        verify(sw)
        sw.trigger("delete")
        const sheet = findChild(nav, "deleteFolderSheet")
        tryVerify(() => sheet.presented, 2000)
        sheet.triggered(0)
        tryVerify(() => NoteStore.totalCount() === 6, 2000)
        compare(NoteStore.folders[NoteStore.folders.length - 1].count, 3)
    }

    // ------------------------------------------------------------ list
    function test_openFolderListsItsNotes() {
        const nav = newStack()
        const page = openFolder(nav, "work")
        compare(page.title, "Work")
        compare(NoteStore.count, 2)
        verify(swipeFor(page, "Planning sync"))
        verify(swipeFor(page, "Talk outline: small tools"))
    }

    function test_pinnedSectionComesFirst() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        const headers = findAll(page, "sectionHeader").filter(h => h.visible)
        verify(headers.length >= 3)
        compare(headers[0].text, "PINNED")
        compare(headers[1].text, "TODAY")
        // still right after the model was reset (a search that matches everything)
        NoteStore.searchText = "g"
        wait(200)
        const again = findAll(page, "sectionHeader").filter(h => h.visible)
        compare(again[0].text, "PINNED")
        compare(again[1].text, "TODAY")
    }

    function test_searchFiltersAndShowsEmptyState() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        const input = findChild(page, "searchInput")
        mouseClick(input)
        tryVerify(() => input.activeFocus, 1000)
        typeText("groc")
        compare(NoteStore.searchText, "groc")
        compare(NoteStore.count, 1)
        input.text = ""
        typeText("zzzz")
        compare(NoteStore.count, 0)
        tryVerify(() => findChild(page, "emptyState").visible, 1000)
        compare(findChild(findChild(page, "emptyState"), "emptyTitle").text, "No Results")
    }

    function test_swipeActionsPinAndDelete() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        swipeFor(page, "Groceries").trigger("pin")
        verify(NoteStore.info("groceries").pinned)
        wait(100)
        swipeFor(page, "Garden ideas").trigger("delete")
        verify(NoteStore.info("garden").deleted > 0)
        compare(NoteStore.count, 7)
        tryCompare(findChild(page, "countLabel"), "text", "7 Notes")
    }

    function test_dragLeftRevealsActions() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        const sw = swipeFor(page, "Planning sync")
        verify(sw)
        const p = sw.mapToItem(tc, sw.width - 40, sw.height / 2)
        mousePress(tc, p.x, p.y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(tc, p.x - i * 18, p.y, 90)
        mouseRelease(tc, p.x - 144, p.y)
        tryVerify(() => sw.opened, 2000)
        sw.close()
        tryVerify(() => !sw.opened, 2000)
    }

    function test_longPressOpensMenuAndDeletes() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        const sw = swipeFor(page, "Groceries")
        const row = findChild(sw, "noteRow")
        const p = row.mapToItem(tc, 120, row.height / 2)
        mousePress(tc, p.x, p.y)
        wait(900)
        mouseRelease(tc, p.x, p.y)
        const menu = findChild(page, "noteMenu")
        tryVerify(() => menu.presented, 2000)
        menu.triggered(3)                // Delete
        verify(NoteStore.info("groceries").deleted > 0)
    }

    function test_galleryToggleSwitchesTheScrollingView() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        compare(page.viewMode, "list")
        mouseClick(findChild(page, "viewToggle"))
        compare(page.viewMode, "grid")
        compare(page.flickable, findChild(page, "noteGrid"))
        tryVerify(() => findAll(page, "noteCard").length >= 4, 2000)
        mouseClick(findAll(page, "noteCard")[0])
        tryCompare(nav, "depth", 3, 3000)
        compare(nav.currentPage.objectName, "editorPage")
    }

    function test_recentlyDeletedRestoreAndEmpty() {
        const nav = newStack()
        const page = openFolder(nav, "trash")
        compare(NoteStore.count, 1)
        swipeFor(page, "Old parking code").trigger("restore")
        compare(NoteStore.count, 0)
        compare(NoteStore.totalCount(), 9)
        tryVerify(() => findChild(page, "emptyState").visible, 1000)
    }

    // ------------------------------------------------------------ editor
    function test_newNoteIsOnlyCreatedWhenTyped() {
        const nav = newStack()
        const before = NoteStore.totalCount()
        const page = openEditorNew(nav)
        compare(page.noteId, "")
        back(nav)
        compare(NoteStore.totalCount(), before)

        const page2 = openEditorNew(nav)
        page2.editor.forceActiveFocus()
        typeText("Hello")
        keyClick(Qt.Key_Return)
        typeText("- one")
        keyClick(Qt.Key_Return)
        typeText("two")
        compare(page2.editor.text, "Hello\n- one\n- two")
        tryVerify(() => page2.noteId !== "", 3000)         // autosave
        compare(NoteStore.body(page2.noteId), "Hello\n- one\n- two")
        compare(NoteStore.totalCount(), before + 1)
        back(nav)
    }

    function test_returnOnEmptyItemEndsTheList() {
        const nav = newStack()
        const page = openEditorNew(nav)
        page.editor.forceActiveFocus()
        typeText("T")
        keyClick(Qt.Key_Return)
        typeText("- a")
        keyClick(Qt.Key_Return)
        keyClick(Qt.Key_Return)
        compare(page.editor.text, "T\n- a\n")
        back(nav)
    }

    function test_toolbarFormatsTheSelection() {
        const nav = newStack()
        const page = openEditorNew(nav)
        const edit = page.editor
        edit.forceActiveFocus()
        typeText("Title")
        keyClick(Qt.Key_Return)
        typeText("make this bold")
        edit.select(11, 15)                              // "this"
        const bar = findChild(page, "formatBar")
        tryVerify(() => bar.visible, 1000)
        mouseClick(findChild(bar, "fmtBold"))
        compare(edit.text, "Title\nmake **this** bold")
        tryVerify(() => findChild(bar, "fmtBold").active, 1000)
        mouseClick(findChild(bar, "fmtBold"))
        compare(edit.text, "Title\nmake this bold")
        edit.cursorPosition = 8
        mouseClick(findChild(bar, "fmtChecklist"))
        compare(edit.text, "Title\n- [ ] make this bold")
        mouseClick(findChild(bar, "fmtBullet"))
        compare(edit.text, "Title\n- make this bold")
        mouseClick(findChild(bar, "fmtHeading"))
        compare(edit.text, "Title\n# make this bold")
        mouseClick(findChild(bar, "fmtDone"))
        tryVerify(() => !bar.visible, 1000)
        back(nav)
    }

    function test_tappingACheckboxTogglesIt() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Groceries"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        wait(200)
        const ed = nav.currentPage
        const boxes = findAll(ed, "checkBox")
        compare(boxes.length, 5)
        verify(!boxes[0].checked)
        verify(boxes[3].checked)
        mouseClick(boxes[0])
        compare(ed.editor.text.split("\n")[1], "- [x] Oat milk")
        tryVerify(() => findAll(ed, "checkBox")[0].checked, 1000)
        mouseClick(findAll(ed, "checkBox")[3])
        compare(ed.editor.text.split("\n")[4], "- [ ] Coffee beans")
        // saved without leaving
        tryVerify(() => NoteStore.body("groceries").indexOf("- [x] Oat milk") >= 0, 3000)
    }

    function test_emptyingAnExistingNoteDeletesIt() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Reading list"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const ed = nav.currentPage
        ed.editor.forceActiveFocus()
        ed.editor.selectAll()
        keyClick(Qt.Key_Delete)
        compare(ed.editor.text, "")
        back(nav)
        verify(!NoteStore.contains("books"))
    }

    function test_shareSheetCopiesText() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Groceries"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const ed = nav.currentPage
        mouseClick(findChild(ed, "shareButton"))
        const sheet = findChild(ed, "shareSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(500)
        mouseClick(findChild(sheet, "shareCopy"))
        verify(sheet.copied)
        verify(!findChild(sheet, "shareNearby").enabled)
    }

    function test_deleteFromTheEditorMenu() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Garden ideas"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const ed = nav.currentPage
        mouseClick(findChild(ed, "moreButton"))
        const more = findChild(ed, "moreSheet")
        tryVerify(() => more.presented, 2000)
        more.triggered(more.actions.length - 1)          // Delete Note
        tryCompare(nav, "depth", 2, 3000)
        verify(NoteStore.info("garden").deleted > 0)
    }
}
