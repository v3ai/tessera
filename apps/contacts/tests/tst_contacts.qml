import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Contacts

// Behaviour tests: touches in, store and screen state out. Mock data, memory-only store.
TestCase {
    id: tc
    name: "Contacts"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { ListPage { } }
        }
    }

    function findChild(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function findAll(item, name, out) {
        out = out || []
        if (item.objectName === name)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], name, out)
        return out
    }
    function init() {
        // The previous test's stack is only deleteLater'd: let it go before the store resets,
        // or its list cancels delegates for rows that no longer exist ("DelegateModel::cancel:
        // index out range"). The filter goes first so the reload builds the full list once.
        wait(0)
        ContactStore.filter = ""
        ContactStore.loadMock()
    }
    function start() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        // At rest: rows laid out, the list at its top, nothing moving (not a fixed wait: slow hosts).
        const list = findChild(nav, "contactList")
        let prev = NaN
        tryVerify(() => {
            const rows = list ? findAll(list, "contactRow") : []
            const y = list ? list.contentY : NaN
            const still = y === prev
            prev = y
            return (rows.length > 0 || ContactStore.count === 0) && still && !list.moving && list.atYBeginning !== false
        }, 3000 * KitSettings.timeoutScale, "the contact list settles")
        wait(50)
        return nav
    }
    function firstRow(nav) {
        const rows = findAll(findChild(nav, "contactList"), "contactRow")
        verify(rows.length > 0)
        rows.sort((a, b) => a.mapToItem(nav, 0, 0).y - b.mapToItem(nav, 0, 0).y)
        return rows.filter(r => r.mapToItem(nav, 0, 0).y > 120)[0]
    }
    function typeText(text) {
        for (const ch of text)
            keyClick(ch)
    }
    function typeInto(field, text) {
        field.input.forceActiveFocus()
        wait(50)
        typeText(text)
    }
    // Scroll the edit form so `item` is on screen.
    function reveal(sheet, item) {
        const f = findChild(sheet, "editForm")
        f.contentY = Math.max(0, item.mapToItem(f.contentItem, 0, 0).y - 200)
        wait(50)
    }
    function openDetail(nav) {
        mouseClick(firstRow(nav))
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        return nav.currentPage
    }

    function test_hardwareTabMovesToTheNextField() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        const given = findChild(findChild(sheet, "fieldGiven"), "fieldInput")
        const family = findChild(findChild(sheet, "fieldFamily"), "fieldInput")
        given.forceActiveFocus()
        verify(given.activeFocus)
        keyClick(Qt.Key_Tab)
        tryVerify(() => family.activeFocus, 1000)
        sheet.close()
    }

    function test_listIsSortedAndStartsAtTheTop() {
        const nav = start()
        const list = findChild(nav, "contactList")
        compare(list.count, ContactStore.count)
        verify(list.count >= 30)
        // The large title and search field are visible at rest (header not scrolled away).
        tryVerify(() => findChild(nav, "searchField").mapToItem(nav, 0, 0).y > 90, 3000 * KitSettings.timeoutScale)
        verify(findChild(nav, "myCard").mapToItem(nav, 0, 0).y > 90)
        compare(findChild(nav, "myCardName").text, "Sam Rivera")
        compare(firstRow(nav).parent.parent.parent.model.bold, "Abernathy")
    }

    // C-4: plain full-width rows; the index overlays them (no gutter), one colour for every letter;
    // "N Contacts" after the last section; a sticky header once a section scrolls under the bar.
    function test_listIsPlainWithOverlayIndexAndFooter() {
        const nav = start()
        const list = findChild(nav, "contactList")
        const scr = findChild(nav, "scrubber")
        verify(scr.visible)
        compare(list.width, nav.width)
        const row = firstRow(nav)
        compare(row.width, nav.width)
        compare(row.height, KitTheme.rowHeight)
        compare(Math.round(scr.mapToItem(nav, scr.width, 0).x), nav.width)
        compare(scr.width, ContactsTokens.indexWidth)
        verify(scr.cellHeight <= ContactsTokens.indexMaxPitch)
        const letters = findAll(scr, "indexLetter")
        compare(letters.length, 27)
        for (const l of letters)
            compare(String(l.color), String(KitTheme.accent))
        const card = findChild(nav, "myCard")
        compare(card.height, ContactsTokens.myCardRowHeight)
        list.positionViewAtEnd()
        wait(100)
        tryCompare(findChild(nav, "contactCount"), "text", ContactStore.totalCount + " Contacts", 2000 * KitSettings.timeoutScale)
        findChild(nav, "listPage").jumpTo("M")
        wait(50)
        const sticky = findChild(nav, "stickyHeader")
        verify(!sticky.visible)                       // M's own header sits right under the bar
        list.contentY += 30
        wait(50)
        tryVerify(() => sticky.visible, 2000 * KitSettings.timeoutScale)
        compare(sticky.letter, "M")
    }

    function test_searchFiltersAndClears() {
        const nav = start()
        const input = findChild(nav, "searchInput")
        input.forceActiveFocus()
        wait(50)
        typeText("berg")
        compare(ContactStore.filter, "berg")
        compare(ContactStore.count, 2)
        compare(findChild(nav, "myCard").visible, false)     // My Card hides while searching
        compare(findChild(nav, "scrubber").visible, false)
        typeText("x")
        compare(ContactStore.count, 0)
        tryCompare(findChild(nav, "emptyState"), "visible", true)
        compare(findChild(nav, "emptyState").title, "No Results for “bergx”")
        // Cancel slides in with the field's focus (a spring); its centre is off the field until then.
        const cancel = findChild(nav, "searchCancel")
        tryCompare(cancel, "opacity", 1, 2000 * KitSettings.timeoutScale)
        mouseClick(cancel)
        compare(ContactStore.filter, "")
        compare(ContactStore.count, ContactStore.totalCount)
        compare(findChild(nav, "emptyState").visible, false)
    }

    function test_sectionIndexJumps() {
        const nav = start()
        const list = findChild(nav, "contactList")
        const scr = findChild(nav, "scrubber")
        verify(scr.visible)
        const m = ContactStore.indexOfSection("M")
        verify(m > 0)
        const startY = list.contentY
        // Press on the "M" cell (13th letter), then drag up to "H".
        mousePress(scr, scr.width / 2, scr.cellHeight * 12.5)
        compare(scr.current, "M")
        verify(list.contentY > startY)
        compare(list.indexAt(40, list.contentY + KitTheme.navBarHeight + ContactsTokens.sectionHeaderHeight + 10), m)
        mouseMove(scr, scr.width / 2, scr.cellHeight * 7.5, 100)
        compare(scr.current, "H")
        mouseRelease(scr, scr.width / 2, scr.cellHeight * 7.5)
        compare(scr.current, "")
        // A letter without rows jumps to the next one that has rows (E has none, F follows).
        verify(ContactStore.indexOfSection("E") < 0)
        mousePress(scr, scr.width / 2, scr.cellHeight * 4.5)
        compare(scr.current, "F")
        mouseRelease(scr, scr.width / 2, scr.cellHeight * 4.5)
    }

    function test_detailShowsContactAndQuickActionsOpenUris() {
        const nav = start()
        const page = openDetail(nav)
        compare(findChild(page, "detailName").text, "Zoe Abernathy")
        compare(findChild(page, "detailAvatar").name, "Zoe Abernathy")
        compare(findAll(page, "phoneRow").length, 1)
        compare(findAll(page, "emailRow").length, 1)
        compare(findChild(page, "birthdayRow").visible, false)
        mouseClick(findChild(page, "actionCall"))
        compare(ContactStore.lastOpened, "tel:+15550143?call=1")
        mouseClick(findChild(page, "actionMessage"))
        compare(ContactStore.lastOpened, "sms:+15550143")
        mouseClick(findChild(page, "actionMail"))
        compare(ContactStore.lastOpened, "mailto:zoe@example.org")
        // video: shown, disabled, tertiary
        const video = findChild(page, "actionVideo")
        verify(video.visible && !video.enabled)
        compare(String(findChild(video, "tileLabel").color), String(KitTheme.tertiaryLabel))
        mouseClick(video)
        compare(ContactStore.lastOpened, "mailto:zoe@example.org")
        // lower-case labels, accent numbers
        compare(findChild(findChild(page, "phoneRow"), "detailLabel").text, "mobile")
        compare(String(findChild(findChild(page, "phoneRow"), "detailValue").color), String(KitTheme.accent))
        // notes always there; empty -> tap opens the edit sheet
        verify(findChild(page, "noteSection").visible)
        verify(findChild(page, "shareRow"))
        verify(findChild(page, "sendMessageRow"))
        nav.pop()
        tryCompare(nav, "depth", 1, 3000 * KitSettings.timeoutScale)
    }

    function test_severalNumbersAskWhichOneToCall() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        compare(findChild(page, "detailName").text, "Ada Brandt")
        compare(findAll(page, "phoneRow").length, 2)
        verify(findChild(page, "birthdayRow").visible)
        compare(findChild(page, "birthdayRow").value, "15 March 1988")
        mouseClick(findChild(page, "actionCall"))
        const chooser = findChild(page, "numberChooser")
        tryCompare(chooser, "presented", true, 2000 * KitSettings.timeoutScale)
        compare(chooser._active[1].text, "work  +1 555 0111")
        wait(400)
        mouseClick(findChild(chooser, "menuItem1"))
        compare(ContactStore.lastOpened, "tel:+15550111?call=1")      // the work number
    }

    function test_createContactWithPhoneAndEmail() {
        const nav = start()
        const before = ContactStore.totalCount
        mouseClick(findChild(nav, "addButton"))
        const sheet = findChild(nav, "listEdit")
        tryCompare(sheet, "presented", true, 2000 * KitSettings.timeoutScale)
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        compare(sheet.title, "New Contact")
        compare(findChild(sheet, "editDone").enabled, false)     // nothing to save yet
        typeInto(findChild(sheet, "fieldGiven"), "Nia")
        compare(findChild(sheet, "editDone").enabled, true)
        typeInto(findChild(sheet, "fieldFamily"), "Quill")
        mouseClick(findChild(sheet, "addPhone"))
        verify(findAll(sheet, "typeButton").filter(b => b.visible).length >= 1)
        typeInto(findChild(sheet, "phoneField0"), "5551234")
        mouseClick(findChild(sheet, "addEmail"))
        typeInto(findChild(sheet, "emailField0"), "nia@quill.example")
        mouseClick(findChild(sheet, "editDone"))
        compare(ContactStore.totalCount, before + 1)
        ContactStore.filter = "quill"
        compare(ContactStore.count, 1)
        const uid = ContactStore.data(ContactStore.index(0, 0), ContactStore.UidRole)
        const c = ContactStore.contact(uid)
        compare(c.name, "Nia Quill")
        compare(c.phones.length, 1)
        compare(c.phones[0].type, "mobile")
        compare(c.phones[0].value, "5551234")
        compare(c.emails[0].value, "nia@quill.example")
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
        tryCompare(nav, "depth", 2, 3000)                 // the new card is shown
        compare(nav.currentPage.uid, uid)
    }

    // The form must render with the software renderer too (a layered list used to come out black).
    function test_editSheetRenders() {
        const nav = start()
        mouseClick(findChild(nav, "addButton"))
        const sheet = findChild(nav, "listEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        wait(100)
        const field = findChild(sheet, "fieldGiven")
        verify(field.visible)
        const p = field.mapToItem(nav, field.width / 2, field.height / 2)
        const img = grabImage(nav)
        const c = img.pixel(Math.round(p.x), Math.round(p.y))
        verify(c.r + c.g + c.b > 0.5, "the first field is drawn, not black: " + c)
        compare(Qt.colorEqual(c, KitTheme.groupedRowBackground), true)
        sheet.dismiss()
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
    }

    function test_editChangesLabelAddressAndBirthday() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        const uid = page.uid
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        compare(sheet.title, "")
        compare(findChild(sheet, "editDone").enabled, false)      // nothing changed yet
        // The form is exactly as tall as its content (no phantom space below the last row).
        const form = findChild(sheet, "editForm")
        const del = findChild(sheet, "editDelete")
        const bottom = del.mapToItem(form.contentItem, 0, del.height).y
        verify(form.contentHeight - bottom < form.bottomPadding + KitTheme.spacing.xxl + 40, "contentHeight " + form.contentHeight + " bottom " + bottom)
        // Relabel the first phone through the label picker.
        mouseClick(findAll(sheet, "typeButton").filter(b => b.visible)[0])
        tryCompare(findChild(sheet, "typePicker"), "presented", true, 2000 * KitSettings.timeoutScale)
        wait(500)
        mouseClick(findChild(sheet, "action2"))          // mobile, home, work, ...
        verify(findChild(sheet, "editDone").enabled)
        // Drop the second number (minus, then Delete) and bump the birthday month.
        const second = findChild(sheet, "phoneField1")
        mouseClick(findChild(second, "removeButton"))
        verify(second.deleting)
        const delBtn = findChild(second, "deleteButton")
        tryVerify(() => delBtn.visible && delBtn.x <= second.width - delBtn.width + 1, 2000 * KitSettings.timeoutScale)
        mouseClick(delBtn)
        typeInto(findChild(sheet, "fieldCompany"), " Ltd")
        const plus = findChild(findChild(sheet, "bdMonthStepper"), "stepperPlus")
        reveal(sheet, plus)
        mouseClick(plus)
        mouseClick(findChild(sheet, "editDone"))
        const c = ContactStore.contact(uid)
        compare(c.phones.length, 1)
        compare(c.phones[0].type, "work")
        compare(c.birthday, "1988-04-15")
        compare(c.org.indexOf("Ltd") > 0, true)
        compare(c.addresses.length, 1)                  // untouched
        compare(c.note.length > 0, true)
        compare(c.extra.length, 0)
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
        // The detail page shows the new data.
        compare(findAll(page, "phoneRow").length, 1)
    }

    function test_swipeDeleteAsksFirst() {
        const nav = start()
        const total = ContactStore.totalCount
        const row = firstRow(nav)
        const swipe = row.parent.parent.parent       // row -> holder -> sliding face -> SwipeActions
        compare(swipe.actions.length, 1)
        swipe.trigger("delete")
        const confirm = findChild(nav, "confirmDelete")
        tryCompare(confirm, "presented", true, 2000 * KitSettings.timeoutScale)
        compare(ContactStore.totalCount, total)           // not yet
        wait(300)
        mouseClick(findChild(confirm, "action0"))
        compare(ContactStore.totalCount, total - 1)
        compare(findChild(nav, "contactList").count, total - 1)
    }

    // C-3 / C-5: no Delete on the card; the edit sheet has it, asks, and the card pops.
    function test_deleteFromEditSheetGoesBack() {
        const nav = start()
        const total = ContactStore.totalCount
        const page = openDetail(nav)
        verify(findChild(page, "deleteRow") === null)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        const del = findChild(sheet, "editDelete")
        verify(del.visible)
        reveal(sheet, del)
        mouseClick(del)
        const confirm = findChild(sheet, "confirmDeleteContact")
        tryCompare(confirm, "presented", true, 2000 * KitSettings.timeoutScale)
        compare(ContactStore.totalCount, total)
        wait(300)
        mouseClick(findChild(confirm, "action0"))
        compare(ContactStore.totalCount, total - 1)
        tryCompare(nav, "depth", 1, 3000 * KitSettings.timeoutScale)
    }

    // C-5: changes are never lost silently.
    function test_cancelWithChangesAsksToDiscard() {
        const nav = start()
        const page = openDetail(nav)
        const uid = page.uid
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        mouseClick(findChild(sheet, "editCancel"))          // no changes: closes
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
        mouseClick(findChild(page, "editButton"))
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        typeInto(findChild(sheet, "fieldCompany"), "Acme")
        verify(sheet.dirty)
        mouseClick(findChild(sheet, "editCancel"))
        const ask = findChild(sheet, "discardSheet")
        tryCompare(ask, "presented", true, 2000 * KitSettings.timeoutScale)
        verify(sheet.presented)
        wait(300)
        mouseClick(findChild(ask, "cancel"))                 // Keep Editing
        tryCompare(ask, "presented", false, 2000 * KitSettings.timeoutScale)
        verify(sheet.presented)
        // A drag down (the sheet dismisses itself) comes back up and asks as well.
        sheet.dismiss()
        tryCompare(ask, "presented", true, 2000 * KitSettings.timeoutScale)
        tryCompare(sheet, "presented", true, 2000 * KitSettings.timeoutScale)
        wait(300)
        mouseClick(findChild(ask, "action0"))                // Discard Changes
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
        compare(ContactStore.contact(uid).org || "", "")
    }

    // C-5: the minus reveals Delete; a tap elsewhere on the row cancels.
    function test_minusRevealsDeleteAndTapCancels() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        const f = findChild(sheet, "phoneField0")
        mouseClick(findChild(f, "removeButton"))
        verify(f.deleting)
        tryVerify(() => findChild(f, "deleteButton").visible, 1000 * KitSettings.timeoutScale)
        mouseClick(f, f.width / 2, f.height / 2)
        verify(!f.deleting)
        compare(findAll(sheet, "fieldInput").length > 0, true)
        verify(findChild(sheet, "phoneField1"))            // nothing removed
        sheet.close()
    }

    // C-5: Return moves to the next field; a focused field low in the form scrolls into view.
    function test_returnMovesFocusAndFieldScrollsIntoView() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        const given = findChild(sheet, "fieldGiven")
        given.focusField()
        verify(given.active)
        keyClick(Qt.Key_Return)
        verify(findChild(sheet, "fieldFamily").active)
        keyClick(Qt.Key_Return)
        verify(findChild(sheet, "fieldCompany").active)
        const form = findChild(sheet, "editForm")
        const year = findChild(sheet, "bdYearField")
        verify(year.visible)
        form.contentY = form.originY
        year.focusField()
        tryVerify(() => {
            const p = year.mapToItem(form, 0, year.height)
            return p.y <= form.height - 16 && p.y > 0
        }, 2000)
        sheet.close()
    }

    // K20: content types per field; no field forces predictions off.
    function test_fieldContentTypes() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        const hints = (name) => findChild(findChild(sheet, name), "fieldInput").inputMethodHints
        compare(findChild(sheet, "fieldGiven").contentType, "name")
        verify(hints("fieldGiven") & Qt.ImhPreferUppercase)
        verify(hints("fieldFamily") & Qt.ImhPreferUppercase)
        verify(hints("phoneField0") & Qt.ImhDialableCharactersOnly)
        verify(hints("emailField0") & Qt.ImhEmailCharactersOnly)
        for (const n of ["fieldGiven", "fieldFamily", "fieldCompany", "fieldJobTitle", "phoneField0", "emailField0"])
            verify(!(hints(n) & Qt.ImhNoPredictiveText), n)
        sheet.close()
    }

    // 4.1 links.
    function test_contactUris() {
        const nav = start()
        const list = findChild(nav, "listPage")
        // new?tel= opens a prefilled new-contact sheet
        list.openUri("x-tessera-contact:new?tel=5550100&name=Parcel%20Desk")
        const sheet = findChild(nav, "listEdit")
        tryCompare(sheet, "presented", true, 2000 * KitSettings.timeoutScale)
        compare(sheet.title, "New Contact")
        compare(findChild(sheet, "phoneField0").text, "5550100")
        compare(sheet.given, "Parcel")
        compare(sheet.family, "Desk")
        verify(findChild(sheet, "editDone").enabled)
        sheet.close()
        tryCompare(sheet, "presented", false, 2000 * KitSettings.timeoutScale)
        // <uid>?edit=1: the card with its edit sheet
        list.openUri("x-tessera-contact:mock-ada?edit=1")
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        compare(nav.currentPage.uid, "mock-ada")
        const edit = findChild(nav.currentPage, "cardEdit")
        tryCompare(edit, "presented", true, 2000 * KitSettings.timeoutScale)
        edit.close()
        // add?tel=: pick a contact, then its edit sheet with the number added
        list.openUri("x-tessera-contact:add?tel=5550177")
        tryCompare(nav, "depth", 1, 3000 * KitSettings.timeoutScale)
        verify(findChild(nav, "pickBanner").visible)
        compare(findChild(nav, "scrubber").visible, false)
        // The link popped the card, cleared the search (the store resets) and swapped the list's
        // header for the banner. Tap the view's current first row once all of that is at rest:
        // stack settled, list still, the row in the same place on two looks.
        const view = findChild(nav, "contactList")
        let prevY = NaN
        tryVerify(() => {
            const d = view.itemAtIndex(0)
            const y = d ? d.mapToItem(nav, 0, 0).y : NaN
            const still = y === prevY
            prevY = y
            return still && !nav.busy && !view.moving
        }, 3000 * KitSettings.timeoutScale, "the list to pick from settles")
        const row = findChild(view.itemAtIndex(0), "contactRow")
        verify(row.mapToItem(nav, 0, 0).y > 120, "the first row is below the bars")
        mouseClick(row)
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        const card = nav.currentPage
        const e2 = findChild(card, "cardEdit")
        tryCompare(e2, "presented", true, 2000 * KitSettings.timeoutScale)
        const n = card.phones.length
        compare(findChild(e2, "phoneField" + n).text, "5550177")
        verify(e2.dirty)
        compare(findChild(nav, "listPage").pickNumber, "")
        e2.close()
    }

    // 4.3: the name fades in as the inline title once it scrolls under the bar.
    function test_cardInlineTitleFadesWithScroll() {
        const nav = start()
        ContactStore.filter = "brandt"
        wait(100)
        const page = openDetail(nav)
        const title = findChild(page, "inlineTitle")
        compare(title.text, "Ada Brandt")
        compare(title.opacity, 0)
        const list = findChild(page, "detailList")
        list.contentY = list.originY - list.topMargin + 400
        wait(50)
        compare(title.opacity, 1)
        // tap an address: copied, with a toast
        list.contentY = list.originY - list.topMargin + 300
        wait(100)
        mouseClick(findChild(page, "addressRow"))
        compare(ContactStore.lastOpened.indexOf("copy:14 Cobble Lane"), 0)
        tryVerify(() => findChild(page, "toast").visible, 1000 * KitSettings.timeoutScale)
        compare(findChild(page, "toastText").text, "Copied")
    }

    function test_myCardCanBeEdited() {
        const nav = start()
        mouseClick(findChild(nav, "myCard"))
        tryCompare(nav, "depth", 2, 3000 * KitSettings.timeoutScale)
        tryCompare(nav, "progress", 1, 3000 * KitSettings.timeoutScale)
        const page = nav.currentPage
        compare(findChild(page, "detailName").text, "Sam Rivera")
        verify(findChild(page, "deleteRow") === null)
        verify(!findChild(page, "actionGroup").visible)
        mouseClick(findChild(page, "editButton"))
        const sheet = findChild(page, "cardEdit")
        tryCompare(sheet, "position", sheet.largeY, 3000 * KitSettings.timeoutScale)
        compare(sheet.title, "My Card")
        typeInto(findChild(sheet, "fieldJobTitle"), "Cartographer")
        mouseClick(findChild(sheet, "editDone"))
        compare(ContactStore.me.title, "Cartographer")
        compare(ContactStore.me.name, "Sam Rivera")
        compare(findChild(page, "detailSubtitle").text, "Cartographer")
    }

    function test_emptyMyCardOffersToAddOne() {
        ContactStore.saveMe({})
        const nav = start()
        compare(findChild(nav, "myCardName").text, "Add My Card")
        mouseClick(findChild(nav, "myCard"))
        const sheet = findChild(nav, "listEdit")
        tryCompare(sheet, "presented", true, 2000 * KitSettings.timeoutScale)
        compare(sheet.title, "My Card")
        compare(nav.depth, 1)
    }

    function test_importAndExport() {
        const nav = start()
        const before = ContactStore.totalCount
        mouseClick(findChild(nav, "moreButton"))
        const more = findChild(nav, "moreSheet")
        tryCompare(more, "presented", true, 2000 * KitSettings.timeoutScale)
        wait(300)
        mouseClick(findChild(more, "action0"))           // Import
        const imp = findChild(nav, "importSheet")
        tryCompare(imp, "position", imp.mediumY, 3000 * KitSettings.timeoutScale)
        const rows = findAll(imp, "importFile")
        verify(rows.length >= 1)
        let sample = null
        for (const r of rows)
            if (r.title === "Sample contacts.vcf")
                sample = r
        verify(sample)
        mouseClick(sample)
        compare(ContactStore.totalCount, before + 2)
        const notice = findChild(nav, "notice")
        tryCompare(notice, "title", "Imported 2 contacts", 2000 * KitSettings.timeoutScale)
        wait(500)
        tryCompare(imp, "presented", false, 2000 * KitSettings.timeoutScale)

        mouseClick(findChild(notice, "alertAction0"))     // dismiss the result alert
        tryCompare(notice, "presented", false, 2000 * KitSettings.timeoutScale)
        mouseClick(findChild(nav, "moreButton"))
        tryCompare(more, "presented", true, 2000 * KitSettings.timeoutScale)
        wait(300)
        mouseClick(findChild(more, "action1"))           // Export all
        tryCompare(notice, "title", "Exported " + (before + 2) + " contacts", 2000 * KitSettings.timeoutScale)
        verify(notice.message.endsWith("Contacts.vcf"))
    }

    function test_longPressOffersContextMenu() {
        const nav = start()
        const row = firstRow(nav)
        const menu = findChild(nav, "rowMenu")
        mousePress(row, 100, 20)
        // The menu opens while the finger is still down; a fixed hold can end too early on a
        // slow host.
        tryCompare(menu, "presented", true, 3000 * KitSettings.timeoutScale)
        mouseRelease(row, 100, 20)
        compare(menu._active.map(r => r.text).join(","), "Call,Message,Share,Delete Contact")
    }

    function test_noContactsShowsEmptyState() {
        ContactStore.setDirectory("")        // an empty, memory-only store
        const nav = start()
        compare(ContactStore.count, 0)
        tryCompare(findChild(nav, "emptyState"), "visible", true)
        compare(findChild(nav, "emptyState").title, "No contacts yet")
        compare(findChild(nav, "scrubber").visible, false)
    }
}
