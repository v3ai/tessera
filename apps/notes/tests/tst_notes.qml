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
    // The visible mouse areas under (x, y) of `item`, back to front, for failure messages.
    function itemAt(item, x, y) {
        const out = []
        const walk = (it) => {
            if (!it.visible || it.opacity === 0)
                return
            const p = it.mapFromItem(item, x, y)
            if (it.acceptedButtons !== undefined && it.contains(p))
                out.push(describe(it) + (it.enabled ? "" : "(disabled)"))
            for (const c of it.children)
                walk(c)
        }
        walk(item)
        return out.join(" < ")
    }
    function describe(it) {
        return it ? (it.objectName || String(it).split("(")[0]) : "null"
    }
    // What a tap on checklist box `i` of editor `ed` would meet: the box, its touch area, the
    // disc and the item the window delivers the press to.
    function boxState(ed, i) {
        const b = findAll(ed, "checkBox")[i]
        if (!b)
            return "no box " + i
        const r = b.mapToItem(ed, 0, 0, b.width, b.height)
        const a = findChild(b, "checkArea")
        const d = findChild(b, "checkDisc")
        const c = b.mapToItem(ed, b.width / 2, b.height / 2)
        return "box " + i + " at " + JSON.stringify(r) + " checked " + b.checked + " pressed " + (a && a.pressed)
            + " enabled " + (a && a.enabled) + " disc " + (d && d.opacity) + "/" + (d && d.scale)
            + " mouse areas " + itemAt(ed, c.x, c.y)
    }
    // Like tryVerify, but the caller builds the failure message afterwards (with the final state).
    function waitUntil(fn, ms) {
        const end = Date.now() + ms
        while (!fn() && Date.now() < end)
            wait(10)
        return fn()
    }
    // Tap checklist box `i` and wait for the editor text to show it toggled.
    function tapBox(ed, i, line, expected) {
        const before = boxState(ed, i)
        mouseClick(findAll(ed, "checkBox")[i])
        if (!waitUntil(() => ed.editor.text.split("\n")[line] === expected, 2000 * KitSettings.timeoutScale))
            fail("line " + line + " is \"" + ed.editor.text.split("\n")[line] + "\", expected \"" + expected
                 + "\"; before the tap: " + before + "; after: " + boxState(ed, i))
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
        tryCompare(nav, "depth", d + 1, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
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
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        wait(150)
        return nav.currentPage
    }
    function back(nav) {
        nav.pop()
        tryCompare(nav, "depth", nav.depth - 1, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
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
        tryVerify(() => sheet.presented, 2000 * KitSettings.timeoutScale)
        wait(500)
        const field = findChild(sheet, "nameField")
        verify(field)
        field.forceActiveFocus()
        typeText("Recipes")
        compare(field.text, "Recipes")
        mouseClick(findChild(sheet, "nameSave"))
        tryVerify(() => NoteStore.folders.length === 7, 2000 * KitSettings.timeoutScale)
        compare(NoteStore.folders[5].name, "Recipes")
        tryVerify(() => findChild(nav, "folderRow_" + NoteStore.folders[5].id) !== null, 2000 * KitSettings.timeoutScale)
    }

    function test_deleteFolderMovesItsNotesToTrash() {
        const nav = newStack()
        const sw = findChild(nav, "folderSwipe_work")
        verify(sw)
        sw.trigger("delete")
        const sheet = findChild(nav, "deleteFolderSheet")
        tryVerify(() => sheet.presented, 2000 * KitSettings.timeoutScale)
        sheet.triggered(0)
        tryVerify(() => NoteStore.totalCount() === 6, 2000 * KitSettings.timeoutScale)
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
        tryVerify(() => input.activeFocus, 1000 * KitSettings.timeoutScale)
        typeText("groc")
        compare(NoteStore.searchText, "groc")
        compare(NoteStore.count, 1)
        input.text = ""
        typeText("zzzz")
        compare(NoteStore.count, 0)
        tryVerify(() => findChild(page, "emptyState").visible, 1000 * KitSettings.timeoutScale)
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
        tryVerify(() => sw.opened, 2000 * KitSettings.timeoutScale)
        sw.close()
        tryVerify(() => !sw.opened, 2000 * KitSettings.timeoutScale)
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
        tryVerify(() => menu.presented, 2000 * KitSettings.timeoutScale)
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
        tryVerify(() => findAll(page, "noteCard").length >= 4, 2000 * KitSettings.timeoutScale)
        mouseClick(findAll(page, "noteCard")[0])
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        compare(nav.currentPage.objectName, "editorPage")
    }

    function test_recentlyDeletedRestoreAndEmpty() {
        const nav = newStack()
        const page = openFolder(nav, "trash")
        compare(NoteStore.count, 1)
        swipeFor(page, "Old parking code").trigger("restore")
        compare(NoteStore.count, 0)
        compare(NoteStore.totalCount(), 9)
        tryVerify(() => findChild(page, "emptyState").visible, 1000 * KitSettings.timeoutScale)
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
        tryVerify(() => bar.visible, 1000 * KitSettings.timeoutScale)
        mouseClick(findChild(bar, "fmtBold"))
        compare(edit.text, "Title\nmake **this** bold")
        tryVerify(() => findChild(bar, "fmtBold").active, 1000 * KitSettings.timeoutScale)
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
        tryVerify(() => !bar.visible, 1000 * KitSettings.timeoutScale)
        back(nav)
    }

    function test_tappingACheckboxTogglesIt() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Groceries"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        wait(200)
        const ed = nav.currentPage
        const boxes = findAll(ed, "checkBox")
        compare(boxes.length, 5)
        verify(!boxes[0].checked)
        verify(boxes[3].checked)
        tapBox(ed, 0, 1, "- [x] Oat milk")
        tryVerify(() => findAll(ed, "checkBox")[0].checked, 1000 * KitSettings.timeoutScale)
        tapBox(ed, 3, 4, "- [ ] Coffee beans")
        // saved without leaving
        tryVerify(() => NoteStore.body("groceries").indexOf("- [x] Oat milk") >= 0, 3000 * KitSettings.timeoutScale)
    }

    function test_emptyingAnExistingNoteDeletesIt() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Reading list"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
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
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        const ed = nav.currentPage
        mouseClick(findChild(ed, "shareButton"))
        const sheet = findChild(ed, "shareSheet")
        tryVerify(() => sheet.presented, 2000 * KitSettings.timeoutScale)
        wait(500)
        mouseClick(findChild(sheet, "shareCopy"))
        verify(sheet.copied)
        verify(!findChild(sheet, "shareNearby").enabled)
    }

    function test_deleteFromTheEditorMenu() {
        const nav = newStack()
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, "Garden ideas"), "noteRow"))
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        const ed = nav.currentPage
        mouseClick(findChild(ed, "moreButton"))
        const more = findChild(ed, "moreSheet")
        tryVerify(() => more.presented, 2000 * KitSettings.timeoutScale)
        more.triggered(more.actions.length - 1)          // Delete Note
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        verify(NoteStore.info("garden").deleted > 0)
    }

    // ------------------------------------------------------------ editor: date, checklists, undo
    function openNote(nav, title) {
        const page = openFolder(nav, "all")
        mouseClick(findChild(swipeFor(page, title), "noteRow"))
        tryCompare(nav, "depth", 3, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        wait(200)
        return nav.currentPage
    }

    function test_editorDateIsModifiedTime() {
        const nav = newStack()
        const ed = openNote(nav, "Weekend trip packing")
        // the row's last-modified time, not the (frozen) now
        compare(findChild(ed, "editorDate").text, "15 June 2026 at 11:25")
        compare(ed.dateLong, NoteStore.info("packing").dateLong)
        ed.editor.forceActiveFocus()
        ed.editor.cursorPosition = ed.editor.length
        typeText("x")
        wait(600)                                           // autosave
        tryCompare(findChild(ed, "editorDate"), "text", "15 June 2026 at 12:00", 2000 * KitSettings.timeoutScale)
    }

    function test_checklistTargetsDoNotOverlap() {
        const nav = newStack()
        const ed = openNote(nav, "Weekend trip packing")
        const boxes = findAll(ed, "checkBox")
        compare(boxes.length, 5)
        for (let i = 1; i < boxes.length; ++i) {
            const a = boxes[i - 1].mapToItem(ed, 0, 0)
            const b = boxes[i].mapToItem(ed, 0, 0)
            // hit bands are disjoint ...
            verify(a.y + boxes[i - 1].height <= b.y + 0.01, "band " + i + " overlaps the previous one")
            // ... and the circles sit at a pitch of at least 28 pt (>= 6 pt gap between 22 pt circles)
            const ca = a.y + boxes[i - 1].discCenterY
            const cb = b.y + boxes[i].discCenterY
            verify(cb - ca >= 28, "pitch " + (cb - ca))
        }
        // every band is 44 pt wide, at most 44 pt high and contains its circle
        for (const b of boxes) {
            verify(b.height <= 44.01)
            verify(b.discCenterY - 11 >= 0 && b.discCenterY + 11 <= b.height + 0.01)
            compare(b.width, 44)
        }
    }

    function test_tapBetweenItemsTogglesNearest() {
        const nav = newStack()
        const ed = openNote(nav, "Weekend trip packing")
        const boxes = findAll(ed, "checkBox")
        const c2 = boxes[2].mapToItem(ed, 0, boxes[2].discCenterY)        // "Rain jacket"
        const c3 = boxes[3].mapToItem(ed, 0, boxes[3].discCenterY)        // "Walking shoes"
        const x = boxes[2].mapToItem(ed, boxes[2].width / 2, 0).x
        const mid = (c2.y + c3.y) / 2
        // a little below the middle is closer to item 3 ...
        const state = "mouse areas " + itemAt(ed, x, mid + 3) + "; " + boxState(ed, 3)
        mouseClick(ed, x, mid + 3)
        if (!waitUntil(() => ed.editor.text.split("\n")[4] === "- [x] Walking shoes", 2000 * KitSettings.timeoutScale))
            fail("the tap below the middle did not toggle item 3; before: " + state + "; after: " + boxState(ed, 3))
        compare(ed.editor.text.split("\n")[3], "- [ ] Rain jacket")
        // ... a little above it is closer to item 2
        mouseClick(ed, x, mid - 3)
        tryCompare(ed.editor, "text", ed.editor.text.replace("- [ ] Rain jacket", "- [x] Rain jacket"),
                   2000 * KitSettings.timeoutScale)
    }

    function test_checkedCircleUsesTheFilledDisc() {
        const nav = newStack()
        const ed = openNote(nav, "Weekend trip packing")
        const boxes = findAll(ed, "checkBox")
        const disc = findChild(boxes[0], "checkDisc")
        verify(boxes[0].checked)
        if (!waitUntil(() => disc.opacity > 0.99 && Math.abs(disc.scale - 1) < 0.01, 1000 * KitSettings.timeoutScale))
            fail("the checked disc did not settle: " + boxState(ed, 0))
        compare(disc.color, NotesTheme.tint)
        const disc2 = findChild(boxes[2], "checkDisc")
        compare(disc2.opacity, 0)
        // grows from 0.6 on the bouncy spring
        let grew = 0
        const disc3 = findChild(findAll(ed, "checkBox")[2], "checkDisc")
        const watch = () => { if (disc3.scale < 0.99 && disc3.opacity > 0) grew++ }
        disc3.scaleChanged.connect(watch)
        tapBox(ed, 2, 3, "- [x] Rain jacket")
        if (!waitUntil(() => Math.abs(disc3.scale - 1) < 0.01, 2000 * KitSettings.timeoutScale))
            fail("the new disc did not settle: " + boxState(ed, 2))
        disc3.scaleChanged.disconnect(watch)
        verify(grew > 0, "the disc did not grow")
    }

    function test_undoFormatIsOneStep() {
        const nav = newStack()
        const ed = openEditorNew(nav)
        const edit = ed.editor
        edit.forceActiveFocus()
        typeText("Title")
        keyClick(Qt.Key_Return)
        typeText("make this bold")
        wait(1100)                                          // the typing group closes
        edit.select(11, 15)
        mouseClick(findChild(findChild(ed, "formatBar"), "fmtBold"))
        compare(edit.text, "Title\nmake **this** bold")
        const undo = findChild(nav, "undoButton")
        verify(undo.visible && undo.enabled)
        wait(100)                                           // the bar buttons re-layout
        mouseClick(undo)
        compare(edit.text, "Title\nmake this bold")       // remove + insert undone together
        compare(edit.selectedText, "this")
        wait(100)                                           // Redo appears: the bar re-layouts
        mouseClick(undo)
        compare(edit.text, "Title\n")                     // then the typed line, in one step
        back(nav)
    }

    function test_undoCheckboxToggle() {
        const nav = newStack()
        const ed = openNote(nav, "Groceries")
        ed.editor.forceActiveFocus()
        wait(100)                                           // the bar buttons re-layout
        const before = ed.editor.text
        tapBox(ed, 1, 2, "- [x] Lemons")
        mouseClick(findChild(nav, "undoButton"))
        compare(ed.editor.text, before)
        verify(!ed.canUndo)
    }

    function test_redo() {
        const nav = newStack()
        const ed = openNote(nav, "Groceries")
        ed.editor.forceActiveFocus()
        wait(100)
        const before = ed.editor.text
        verify(!findChild(nav, "redoButton").visible)       // hidden while there is nothing to redo
        tapBox(ed, 0, 1, "- [x] Oat milk")
        const after = ed.editor.text
        mouseClick(findChild(nav, "undoButton"))
        compare(ed.editor.text, before)
        const redo = findChild(nav, "redoButton")
        tryVerify(() => redo.visible, 1000 * KitSettings.timeoutScale)
        wait(100)
        mouseClick(redo)
        compare(ed.editor.text, after)
        tryVerify(() => !redo.visible, 1000 * KitSettings.timeoutScale)
    }

    function test_typingGroupsBreakOnPause() {
        const nav = newStack()
        const ed = openEditorNew(nav)
        ed.editor.forceActiveFocus()
        typeText("abc")
        wait(1100)
        typeText("def")
        ed.undo()
        compare(ed.editor.text, "abc")
        ed.undo()
        compare(ed.editor.text, "")
        back(nav)
    }

    function test_selectionKeepsLabelColouredText() {
        const nav = newStack()
        const ed = openNote(nav, "Groceries")
        // no opaque accent block with white text (it revealed the hidden checklist markers)
        compare(ed.editor.selectedTextColor, KitTheme.label)
        verify(ed.editor.selectionColor.a < 0.6)
    }
}
