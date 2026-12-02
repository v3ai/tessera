import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Phone

// Behaviour tests for Recents, Favorites, Contacts, the contact card and Voicemail.
// Runs against the mock backends (TESSERA_MOCK=1) and the shared mock address book (the Contacts
// app's people: Amir Haddad +1 555 0101, Ada Brandt with a mobile and a work number, ...).
PhoneTestCase {
    name: "PhoneLists"

    // ------------------------------------------------------------------ recents

    function test_recentsHasALargeTitleAndFiltersMissed() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        compare(page.title, "Recents")
        compare(page.largeTitle, true)
        const all = page.filter.count
        verify(all >= 8)
        mouseClick(find(page, "segment1"))
        compare(page.filter.missedOnly, true)
        compare(KitHaptics.lastEvent, "selection")
        verify(page.filter.count < all)
        for (let i = 0; i < page.filter.count; ++i)
            compare(page.filter.get(i).missed, true)
        mouseClick(find(page, "segment0"))
        compare(page.filter.count, all)
        tryCompare(find(page, "recentsList"), "count", all, 1000)
    }

    function test_threeMissedCallsBecomeOneRowAndEditDeletesIt() {
        const r = make()
        r.callLog.clear()
        const t = Date.now()
        r.callLog.add("+49 555 0118", "", "in", 30, t - 4 * 60000)
        for (let i = 3; i > 0; --i)
            r.callLog.add("+1 555 0101", "", "missed", 0, t - i * 60000)
        openTab(r, 1)
        const page = find(r, "recentsPage")
        compare(page.filter.count, 2)
        const row = recentRow(page, "+1 555 0101")
        verify(row)
        compare(find(row, "rowTitle").text, "Amir Haddad (3)")
        compare(find(row, "rowTitle").color, KitTheme.red)
        compare(find(row, "rowSubtitle").text, "mobile")

        // Edit -> minus -> Delete
        mouseClick(find(page, "editButton"))
        compare(page.editing, true)
        tryVerify(() => find(row, "recentRowContent").shift > 39, 2000)
        compare(find(row, "infoButton").enabled, false)
        mouseClick(find(row, "minusButton"))
        tryVerify(() => row.opened, 2000)
        wait(300)
        mouseClick(find(row, "swipeAction_delete"))
        tryCompare(page.filter, "count", 1, 2000)
        compare(r.callLog.count, 1)
        compare(r.callLog.missedCount, 0)
        mouseClick(find(page, "doneButton"))
        compare(page.editing, false)
        wait(600)
    }

    function test_recentRowsShowLabelsUnknownAndOutgoing() {
        const r = make()
        r.callLog.clear()
        r.callLog.add("+1 555 0148", "", "missed", 0)
        r.callLog.add("+1 555 0190", "Ada Brandt", "out", 12)
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const unknown = recentRow(page, "+1 555 0148")
        compare(find(unknown, "rowTitle").text, "+1 555 0148")
        compare(find(unknown, "rowSubtitle").text, "unknown")
        tryCompare(find(unknown, "avatarSilhouette"), "visible", true, 1000)
        const ada = recentRow(page, "+1 555 0190")
        compare(find(ada, "rowTitle").text, "Ada Brandt")
        compare(find(ada, "rowSubtitle").text, "work")
        compare(find(ada, "rowAvatar").visible, true)
        compare(find(ada, "avatarInitials").text, "AB")
    }

    function test_recentsSwipeDeleteRemovesTheRow() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const rows = page.filter.count
        const n = r.callLog.count
        const victim = page.filter.get(1)
        recentRow(page, victim.number).trigger("delete")
        compare(r.callLog.count, n - victim.count)
        tryCompare(page.filter, "count", rows - 1, 1000)
    }

    function test_recentsRealSwipeRevealsDeleteAndFullSwipeDeletes() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const first = page.filter.get(0)
        const row = recentRow(page, first.number)
        const y = row.mapToItem(page, 0, row.height / 2).y
        mousePress(page, 300, y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(page, 300 - i * 10, y, 90)
        mouseRelease(page, 220, y)
        tryVerify(() => row.opened, 2000)
        verify(row.revealed > 40)
        wait(600)
        // a long drag past 60 % of the width deletes without asking
        const rows = page.filter.count
        const second = page.filter.get(1)
        const row2 = recentRow(page, second.number)
        const y2 = row2.mapToItem(page, 0, row2.height / 2).y
        mousePress(page, 370, y2)
        for (let i = 1; i <= 12; ++i)
            mouseMove(page, 370 - i * 25, y2, 90)
        // crossed the full-swipe threshold (on a loaded machine the last moves may still be queued)
        tryCompare(KitHaptics, "lastEvent", "impact-light", 2000)
        mouseRelease(page, 70, y2)
        tryCompare(page.filter, "count", rows - 1, 3000)
        verify(r.callLog.getById(second.id).id === undefined)
        wait(800)
    }

    function test_tappingARecentCallsBack() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const first = page.filter.get(0)
        const row = recentRow(page, first.number)
        const top = row.mapToItem(page, 0, 0).y
        mouseClick(page, 120, top + row.height / 2)
        compare(r.engine.state, CallEngine.Dialing)
        compare(r.engine.number, first.number)
        r.engine.hangup()
    }

    function test_infoOpensTheCardWithTheRowsCalls() {
        const r = make()
        r.callLog.clear()
        const t = Date.now()
        r.callLog.add("+1 555 0101", "", "missed", 0, t - 120000)
        r.callLog.add("+1 555 0101", "", "missed", 0, t - 60000)
        openTab(r, 1)
        const page = find(r, "recentsPage")
        // The rows grow in when Recents first shows, and a row clips its info button: tap once
        // the row is whole (a slow host is still growing it after openTab()).
        const row = recentRow(page, "+1 555 0101")
        tryCompare(row, "height", PhoneTokens.phoneRowHeight, 2000 * KitSettings.timeoutScale)
        mouseClick(find(row, "infoButton"))
        const card = pushed("recentsStack", r)
        compare(card.objectName, "contactCard")
        compare(find(card, "cardName").text, "Amir Haddad")
        const group = find(card, "recentCallsGroup")
        compare(group.visible, true)
        compare(find(card, "recentCallsDay").text, "Today")
        verify(find(group, "recentCall1"))
        compare(find(find(group, "recentCall0"), "recentCallKind").text, "Missed Call")
        compare(find(card, "cardNumber0").label, "mobile")
        mouseClick(find(card, "tileCall"))
        compare(r.engine.number, "+1 555 0101")
        r.engine.hangup()
        wait(100)
        find(r, "recentsStack").pop()
        tryCompare(find(r, "recentsStack"), "depth", 1, 3000)
        wait(800)
    }

    function test_unknownCardOffersCreateAndAdd() {
        const r = make()
        openTab(r, 1)
        const stack = find(r, "recentsStack")
        r.openCard(stack, { number: "+1 555 0148", calls: r.callLog.forNumber("+1 555 0148") })
        const card = pushed("recentsStack", r)
        compare(find(card, "cardName").text, "+1 555 0148")
        compare(find(card, "cardEdit").visible, false)
        compare(find(card, "tileMail").enabled, false)
        compare(find(card, "tileVideo").enabled, false)
        compare(find(card, "unknownGroup").visible, true)
        compare(find(card, "actionsGroup").visible, false)
        mouseClick(find(card, "createContact"))
        compare(r.links.lastOpened, "x-tessera-contact:new?tel=%2B1%20555%200148")
        mouseClick(find(card, "addToContact"))
        compare(r.links.lastOpened, "x-tessera-contact:add?tel=%2B1%20555%200148")
        wait(800)
    }

    function test_recentsContextMenuCopiesAndMessages() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const first = page.filter.get(0)
        const content = find(recentRow(page, first.number), "recentRowContent")
        mousePress(content, 120, 30)
        wait(700)
        mouseRelease(content, 120, 30)
        const menu = find(r, "recentsMenu")
        tryCompare(menu, "presented", true, 1000)
        const texts = page._menuRows.map(x => x.text)
        compare(texts[0], "Call")
        compare(texts[1], "Send Message")
        verify(texts.indexOf("Copy Number") > 0)
        compare(texts[texts.length - 1], "Delete from Recents")
        wait(400)
        mouseClick(find(menu, "menuItem" + texts.indexOf("Copy Number")))
        compare(r.links.clipboard, first.number)
        settle(r)
    }

    function test_clearAllRecentsInEditMode() {
        const r = make()
        openTab(r, 1)
        mouseClick(find(r, "editButton"))
        wait(100)
        mouseClick(find(r, "clearButton"))
        wait(400)
        mouseClick(find(find(r, "clearSheet"), "action0"))
        tryCompare(r.callLog, "count", 0, 2000)
        tryCompare(find(r, "recentsEmpty"), "visible", true, 2000)
        compare(find(r, "recentsEmpty").title, "No Recents")
        compare(find(r, "recentsPage").editing, false)
        settle(r)
    }

    function test_aNewCallGrowsIntoTheListAndIsSeen() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const rows = page.filter.count
        r.callLog.add("+1 555 0777", "", "missed", 0)
        compare(page.filter.count, rows + 1)
        compare(page.filter.get(0).number, "+1 555 0777")
        wait(16)
        const row = recentRow(page, "+1 555 0777")
        verify(row)
        verify(row.height < PhoneTokens.phoneRowHeight)      // grows in
        tryCompare(row, "height", PhoneTokens.phoneRowHeight, 2000)
        compare(find(r, "tabBadge1").count, 0)                // missed while visible: seen
        openTab(r, 0)
        compare(find(r, "tabBadge1").count, 0)
    }

    function test_missedBadgeShowsUntilRecentsIsOpened() {
        const r = make()
        compare(find(r, "tabBadge1").count, r.callLog.missedCount)
        verify(find(r, "tabBadge1").count > 0)
        openTab(r, 1)
        compare(find(r, "tabBadge1").count, 0)
        openTab(r, 3)
        compare(find(r, "tabBadge1").count, 0)
    }

    // ------------------------------------------------------------------ favorites

    function favoriteRow(page, number, action) {
        const list = find(page, "favoritesList")
        const favs = page.app.favorites
        for (let i = 0; i < favs.count; ++i) {
            const f = favs.get(i)
            if (f.number === number && (!action || f.action === action))
                return list.itemAtIndex(i)
        }
        return null
    }

    function test_tappingAFavoritePerformsItsAction() {
        const r = make()
        openTab(r, 0)
        const page = find(r, "favoritesPage")
        const callFav = r.favorites.get(0)
        compare(callFav.action, "call")
        const row = favoriteRow(page, callFav.number)
        compare(find(row, "rowTitle").text, "Ada Brandt")
        const top = row.mapToItem(page, 0, 0).y
        mouseClick(page, 120, top + row.height / 2)
        compare(r.engine.number, callFav.number)
        r.engine.hangup()
        tryVerify(() => !r.engine.present, 3000)
        // Amir is a "message" favorite: tapping opens Messages
        const msg = favoriteRow(page, "+1 555 0101", "message")
        verify(msg)
        mouseClick(page, 120, msg.mapToItem(page, 0, 0).y + msg.height / 2)
        compare(r.links.lastOpened, "sms:+15550101")
    }

    function test_favoriteSwipeRemoves() {
        const r = make()
        openTab(r, 0)
        const page = find(r, "favoritesPage")
        const n = r.favorites.count
        const n0 = r.favorites.get(0).number, n1 = r.favorites.get(1).number
        favoriteRow(page, n0).trigger("remove")
        wait(50)
        favoriteRow(page, n1).trigger("remove")
        compare(r.favorites.count, n - 2)
        verify(!r.favorites.contains(n0))
        verify(!r.favorites.contains(n1))
    }

    function test_dragHandleReordersFavorites() {
        const r = make()
        openTab(r, 0)
        const page = find(r, "favoritesPage")
        const first = r.favorites.get(0).number, second = r.favorites.get(1).number, third = r.favorites.get(2).number
        mouseClick(find(page, "favoritesEditButton"))
        compare(page.editing, true)
        const row = favoriteRow(page, first)
        tryVerify(() => find(row, "dragHandle").visible && find(row, "favoriteRowContent").shift > 39, 2000)
        const handle = find(row, "dragHandle")
        const p = handle.mapToItem(page, handle.width / 2, handle.height / 2)
        KitHaptics.reset()
        mousePress(page, p.x, p.y)
        for (let i = 1; i <= 10; ++i)
            mouseMove(page, p.x, p.y + i * 13, 90)          // 130 pt: past two rows
        compare(page.dragSlot, 2)
        verify(KitHaptics.eventCount >= 2)                   // a tick per slot
        mouseRelease(page, p.x, p.y + 130)
        compare(r.favorites.get(0).number, second)
        compare(r.favorites.get(1).number, third)
        compare(r.favorites.get(2).number, first)
        tryVerify(() => Math.abs(favoriteRow(page, first).y - 2 * PhoneTokens.phoneRowHeight) < 0.5, 1000)
        mouseClick(find(page, "favoritesDoneButton"))
        compare(page.editing, false)
        wait(600)
    }

    function test_addFavoriteThroughThePicker() {
        const r = make()
        openTab(r, 0)
        r.favorites.clear()
        compare(find(r, "favoritesEmpty").visible, true)
        mouseClick(find(r, "addFavoriteButton"))
        const picker = find(r, "favoritesPicker")
        tryCompare(picker, "presented", true, 1000)
        settle(r)
        const list = find(picker, "pickerList")
        compare(list.count, 37)
        // Zoe Abernathy (first row) has one number: added directly, as a call
        const row = find(picker, "contactRow0")
        mouseClick(row, 100, row.height / 2)
        compare(r.favorites.count, 1)
        compare(r.favorites.get(0).name, "Zoe Abernathy")
        compare(r.favorites.get(0).action, "call")
        tryCompare(picker, "presented", false, 2000)
        settle(r)

        // Ada Brandt has two numbers: a second step to pick one, to call or to message
        mouseClick(find(r, "addFavoriteButton"))
        tryCompare(picker, "presented", true, 1000)
        settle(r)
        find(picker, "contactsSearch").textEdited("brandt")
        tryCompare(list, "count", 1, 1000)
        wait(100)
        mouseClick(find(picker, "contactRow0"), 100, 22)
        tryCompare(find(picker, "pickerNumbers"), "visible", true, 1000)
        compare(picker.title, "Ada Brandt")
        mouseClick(find(picker, "pickMessage1"))
        compare(r.favorites.count, 2)
        compare(r.favorites.get(1).number, "+1 555 0190")
        compare(r.favorites.get(1).action, "message")
        tryCompare(picker, "presented", false, 2000)
        compare(r.contacts.filter, "")                       // the Contacts tab was not filtered
        settle(r)
    }

    // ------------------------------------------------------------------ contacts

    function test_contactsTabMatchesTheContactsList() {
        const r = make()
        openTab(r, 2)
        const page = find(r, "contactsPage")
        const list = find(page, "contactsList")
        compare(list.count, 37)
        compare(find(page, "myCardRow").visible, true)
        compare(find(page, "contactsIndex").visible, true)
        compare(list.width, page.width)                      // the index overlays, no gutter
        const row = find(page, "contactRow0")
        compare(row.height, 44)                              // same metrics as the Contacts app
        compare(find(row, "rowTitle").x, 16)
        compare(find(row, "rowTitle").text, "Zoe <b>Abernathy</b>")
        list.positionViewAtEnd()
        wait(100)
        compare(find(page, "contactsFooter").text, "37 Contacts")
    }

    function test_indexJumpsToTheSection() {
        const r = make()
        openTab(r, 2)
        const page = find(r, "contactsPage")
        const list = find(page, "contactsList")
        const idx = find(page, "contactsIndex")
        KitHaptics.reset()
        const letterW = idx.pitch
        // "Q" has nobody: the next section with people (R) is used
        mousePress(idx, 8, letterW * 16 + 2)
        compare(idx.current, "R")
        compare(KitHaptics.lastEvent, "selection")
        mouseRelease(idx, 8, letterW * 16 + 2)
        compare(idx.current, "")
        wait(50)
        const row = r.contacts.rowForSection("R")
        verify(row > 0)
        const item = list.itemAtIndex(row)
        verify(item)
        verify(item.y >= list.contentY - 1 && item.y + item.height <= list.contentY + list.height + 1,
               "R row at " + item.y + ", view " + list.contentY)
    }

    function test_contactsSearchFiltersAndOpensTheCard() {
        const r = make()
        openTab(r, 2)
        const page = find(r, "contactsPage")
        const total = r.contacts.count
        tryVerify(() => listFilled(find(page, "contactsList")), 3000 * KitSettings.timeoutScale,
                  "the contacts list created its rows")
        find(page, "contactsSearch").textEdited("weber")
        compare(r.contacts.count, 1)
        compare(find(page, "myCardRow").visible, false)
        compare(find(page, "contactsIndex").visible, false)
        wait(200)
        const row = find(page, "contactRow0")
        mouseClick(row, 150, row.height / 2)
        const card = pushed("contactsStack", r)
        compare(find(card, "cardName").text, "Jonas Weber")
        find(page, "contactsSearch").cancelled()
        compare(r.contacts.count, total)
        settle(r)
    }

    function test_searchWithoutResultsSaysSo() {
        const r = make()
        openTab(r, 2)
        const page = find(r, "contactsPage")
        find(page, "contactsSearch").textEdited("zzzz")
        compare(r.contacts.count, 0)
        const empty = find(page, "contactsEmpty")
        compare(empty.visible, true)
        compare(empty.title, "No Results for \u201Czzzz\u201D")
        find(page, "contactsSearch").textEdited("5550101")    // by digits
        compare(r.contacts.count, 1)
        find(page, "contactsSearch").cancelled()
    }

    function test_cardShowsFieldsActionsAndFavoriteToggle() {
        const r = make()
        openTab(r, 2)
        r.openCard(find(r, "contactsStack"), { uid: "mock-01" })
        const card = pushed("contactsStack", r)
        compare(find(card, "cardName").text, "Ada Brandt")
        compare(find(card, "cardSubtitle").text, "Brandt Cycles \u00B7 Workshop lead")
        compare(find(card, "cardNumber0").label, "mobile")
        compare(find(card, "cardNumber1").label, "work")
        compare(find(card, "cardEmail0").label, "home")
        compare(find(card, "cardAddress0").visible, true)
        verify(find(card, "cardBirthday").value.indexOf("1988") > 0)
        compare(find(card, "recentCallsGroup").visible, false)
        // two numbers: the call tile asks which one
        mouseClick(find(card, "tileCall"))
        const chooser = find(card, "numberChooser")
        tryCompare(chooser, "presented", true, 1000)
        wait(400)
        mouseClick(find(chooser, "menuItem1"))
        compare(r.engine.number, "+1 555 0190")
        r.engine.hangup()
        tryVerify(() => !r.engine.present, 3000)
        settle(r)
        // favorites (at the end of the card)
        const cardList = find(card, "cardList")
        cardList.contentY = cardList.originY + cardList.contentHeight - cardList.height + cardList.bottomMargin
        wait(100)
        const fav = find(card, "favoriteToggle")
        compare(fav.value, "Remove from Favorites")         // Ada is a mock favorite
        mouseClick(fav)
        compare(r.favorites.contains("+1 555 0100"), false)
        compare(fav.value, "Add to Favorites")
        mouseClick(fav)
        compare(r.favorites.contains("+1 555 0100"), true)
        // Edit and Share go to Contacts / the clipboard
        mouseClick(find(card, "cardEdit"))
        compare(r.links.lastOpened, "x-tessera-contact:mock-01?edit=1")
        const share = find(card, "shareContact")
        wait(400)
        mouseClick(share)
        verify(r.links.clipboard.indexOf("FN:Ada Brandt") > 0, r.links.clipboard)
        compare(find(card, "toast").shown, true)
        settle(r)
    }

    function test_cardInlineTitleFadesInWithTheScroll() {
        const r = make()
        openTab(r, 2)
        r.openCard(find(r, "contactsStack"), { uid: "mock-01" })
        const card = pushed("contactsStack", r)
        const title = find(card, "cardInlineTitle")
        compare(title.opacity, 0)
        const list = find(card, "cardList")
        list.contentY = list.contentY + 200
        wait(50)
        compare(title.opacity, 1)
        settle(r)
    }

    // ------------------------------------------------------------------ voicemail

    function test_voicemailSetNumberAndCall() {
        const r = make()
        openTab(r, 4)
        const page = find(r, "voicemailPage")
        compare(find(page, "voicemailEmpty").visible, true)
        page.openSetNumber()
        const sheet = find(r, "voicemailSheet")
        tryCompare(sheet, "presented", true, 1000)
        settle(r)
        const field = find(sheet, "voicemailField")
        field.text = "+1 555 0000"
        mouseClick(find(sheet, "voicemailSave"))
        compare(r.settings.voicemailNumber, "+1 555 0000")
        tryCompare(sheet, "presented", false, 2000)
        compare(find(page, "voicemailSet").visible, true)
        compare(find(page, "voicemailNumber").text, "+1 555 0000")
        mouseClick(find(page, "callVoicemailButton"))
        compare(r.engine.number, "+1 555 0000")
        tryCompare(r.engine, "present", true, 1000)
        r.engine.hangup()
        tryVerify(() => !r.engine.present, 3000)
        r.settings.voicemailNumber = ""
        settle(r)
    }
}
