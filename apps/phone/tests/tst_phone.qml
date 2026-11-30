import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Phone

// Behaviour tests: touches in, state out. Runs against the mock backends (TESSERA_MOCK=1).
TestCase {
    id: tc
    name: "Phone"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: rootComp
        PhoneRoot {
            width: 393
            height: 807
        }
    }

    function find(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = find(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function findAll(item, name, out) {
        if (item.objectName === name)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], name, out)
        return out
    }
    // Let springs and the call screen settle before the page tree is destroyed.
    property var current: null
    function cleanup() {
        if (current) {
            const screen = find(current, "callScreen")
            current.engine.hangup()
            tryVerify(() => !current.engine.present && !screen.moving, 5000)
            current = null
        }
        wait(300)
    }
    function make() {
        const r = createTemporaryObject(rootComp, tc)
        verify(r)
        r.engine.mockDelay = 20
        current = r
        wait(250)           // first polish pass
        return r
    }
    function openTab(r, i) {
        mouseClick(find(r, "tab" + i))
        wait(150)
    }
    function key(r, d) {
        mouseClick(find(find(r, "keypadPage"), "key_" + d))
    }
    function keypad(r) { return find(r, "keypadPage") }

    // ------------------------------------------------------------------ keypad

    function test_keysTypeDigitsAndDeleteRemovesThem() {
        const r = make()
        openTab(r, 3)
        const kp = keypad(r)
        for (const d of ["5", "5", "5", "*", "#"])
            key(r, d)
        compare(kp.number, "555*#")
        compare(find(kp, "numberDisplay").text, "555*#")
        wait(250)           // the delete button fades in
        mouseClick(find(kp, "deleteButton"))
        compare(kp.number, "555*")
        wait(200)
        // held delete repeats until empty
        const del = find(kp, "deleteButton")
        mousePress(del, 10, 10)
        wait(1500)
        mouseRelease(del, 10, 10)
        compare(kp.number, "")
        tryCompare(del, "visible", false, 2000)
    }

    function test_longPressZeroTurnsIntoPlus() {
        const r = make()
        openTab(r, 3)
        const kp = keypad(r)
        key(r, "4")
        const zero = find(kp, "key_0")
        mousePress(zero, 20, 20)
        wait(700)
        mouseRelease(zero, 20, 20)
        compare(kp.number, "4+")
        // a plain tap still types 0
        key(r, "0")
        compare(kp.number, "4+0")
    }

    function test_keyPressPlaysToneHookAndHaptic() {
        const r = make()
        openTab(r, 3)
        KitHaptics.reset()
        key(r, "7")
        compare(r.engine.lastTone, "7")
        verify(KitHaptics.eventCount > 0)
    }

    function test_callButtonDialsShowsCallScreenAndLogsTheCall() {
        const r = make()
        openTab(r, 3)
        const before = r.callLog.count
        for (const d of ["5", "5", "5", "0", "1", "7", "8"])
            key(r, d)
        mouseClick(find(keypad(r), "callButton"))
        compare(r.engine.number, "5550178")
        compare(find(r, "callName").text, "Jonas Berg")      // the number matches a contact by its tail
        compare(keypad(r).number, "")                 // the pad is ready for the next number
        const screen = find(r, "callScreen")
        tryCompare(screen, "shown", true, 1000)
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)
        tryVerify(() => r.engine.duration >= 1, 3000)
        verify(/^0:\d\d$/.test(find(screen, "callStatus").text))

        mouseClick(find(screen, "endCallButton"))
        compare(r.engine.state, CallEngine.Ended)
        compare(r.callLog.count, before + 1)
        const entry = r.callLog.get(0)
        compare(entry.direction, "out")
        compare(entry.number, "5550178")
        verify(entry.duration >= 1)
        tryCompare(screen, "shown", false, 3000)      // slides away after "call ended"
    }

    function test_emptyCallButtonRecallsTheLastDialledNumber() {
        const r = make()
        openTab(r, 3)
        let last = ""
        for (let i = 0; i < r.callLog.count && last === ""; ++i)
            if (r.callLog.get(i).direction === "out")
                last = r.callLog.get(i).number
        verify(last !== "")
        mouseClick(find(keypad(r), "callButton"))
        compare(keypad(r).number, last)               // first tap only fills the number in
        compare(r.engine.state, CallEngine.Idle)
        mouseClick(find(keypad(r), "callButton"))
        compare(r.engine.state, CallEngine.Dialing)
        r.engine.hangup()
    }

    // ------------------------------------------------------------------ call screen

    function test_callControlsMuteSpeakerHoldAndDtmf() {
        const r = make()
        r.call("+1 555 0178")
        const screen = find(r, "callScreen")
        tryCompare(r.engine, "state", CallEngine.Active, 3000)
        tryVerify(() => screen.slide > 0.99, 3000)

        mouseClick(find(screen, "muteButton"))
        compare(r.engine.muted, true)
        mouseClick(find(screen, "muteButton"))
        compare(r.engine.muted, false)
        mouseClick(find(screen, "speakerButton"))
        compare(r.engine.speaker, true)
        mouseClick(find(screen, "holdButton"))
        compare(r.engine.state, CallEngine.Held)
        compare(find(screen, "callStatus").text.indexOf("on hold"), 0)
        mouseClick(find(screen, "holdButton"))
        compare(r.engine.state, CallEngine.Active)

        // the in-call keypad sends DTMF
        mouseClick(find(screen, "keypadButton"))
        compare(screen.showKeypad, true)
        wait(250)
        const pad = find(screen, "dtmfPad")
        mouseClick(find(pad, "key_4"))
        mouseClick(find(pad, "key_2"))
        mouseClick(find(pad, "key_#"))
        compare(r.engine.dtmf, "42#")
        compare(find(screen, "dtmfDisplay").text, "42#")
        mouseClick(find(screen, "hideKeypad"))
        compare(screen.showKeypad, false)
        r.engine.hangup()
    }

    function test_callStartedElsewhereIsShownAndLogged() {
        const r = make()
        const before = r.callLog.count
        r.engine.simulateRemoteCall("+1 555 0142", true)   // the shell answered it
        const screen = find(r, "callScreen")
        tryCompare(screen, "shown", true, 1000)
        compare(find(screen, "callName").text, "Mira Okonkwo")   // resolved from the contacts
        r.engine.simulateRemoteHangup()
        compare(r.callLog.count, before + 1)
        compare(r.callLog.get(0).direction, "in")
        compare(r.callLog.get(0).name, "Mira Okonkwo")
        tryCompare(screen, "shown", false, 3000)
    }

    function test_unansweredIncomingCallBecomesMissedAndStaysOffTheCallScreen() {
        const r = make()
        const before = r.callLog.missedCount
        r.engine.simulateIncomingRing("+1 555 0199")   // the shell shows this one, not us
        compare(r.engine.state, CallEngine.Ringing)
        compare(r.engine.present, false)
        compare(find(r, "callScreen").shown, false)
        r.engine.simulateRemoteHangup()                // nobody answered
        compare(r.callLog.missedCount, before + 1)
        compare(r.callLog.get(0).direction, "missed")
        compare(find(r, "tabBadge1").count, before + 1)
    }

    // ------------------------------------------------------------------ recents

    function test_recentsSegmentsFilterMissed() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const all = page.filter.count
        verify(all >= 8)
        mouseClick(find(page, "segment1"))
        compare(page.filter.missedOnly, true)
        compare(page.filter.count, r.callLog.missedCount)
        verify(page.filter.count < all)
        mouseClick(find(page, "segment0"))
        compare(page.filter.count, all)
    }

    function test_recentsSwipeDeleteRemovesTheRow() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const n = r.callLog.count
        const row = find(page, "recentRow1")
        verify(row)
        row.trigger("delete")
        compare(r.callLog.count, n - 1)
        compare(page.filter.count, n - 1)
    }

    function test_recentsRealSwipeRevealsDelete() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const row = find(page, "recentRow0")
        const y = row.mapToItem(page, 0, row.height / 2).y
        mousePress(page, 300, y)
        for (let i = 1; i <= 8; ++i)
            mouseMove(page, 300 - i * 10, y, 90)
        mouseRelease(page, 220, y)
        tryVerify(() => row.opened, 2000)
        compare(row.revealed > 40, true)
        wait(1200)
    }

    function test_tappingARecentCallsBack() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const row = find(page, "recentRow0")
        const top = row.mapToItem(page, 0, 0).y
        mouseClick(page, 120, top + row.height / 2)
        compare(r.engine.state, CallEngine.Dialing)
        compare(r.engine.number, r.callLog.get(0).number)
        r.engine.hangup()
    }

    function test_infoButtonOpensDetailWithHistoryAndBackReturns() {
        const r = make()
        openTab(r, 1)
        const stack = find(r, "recentsStack")
        const page = find(r, "recentsPage")
        const infos = findAll(page, "infoButton", [])
        verify(infos.length > 0)
        mouseClick(infos[0])
        tryCompare(stack, "depth", 2, 3000)
        tryCompare(stack, "progress", 1, 3000)
        const detail = stack.currentPage
        compare(detail.objectName, "detailPage")
        compare(find(detail, "detailName").text, "Mira Okonkwo")
        verify(find(detail, "detailHistory0"))
        compare(find(detail, "detailNumber1").subtitle, "Work")   // second number of the contact
        mouseClick(find(detail, "detailCall"))
        compare(r.engine.number, "+1 555 0142")
        r.engine.hangup()
        wait(100)
        stack.pop()
        tryCompare(stack, "depth", 1, 3000)
        wait(1200)
    }

    function test_clearAllRecentsEmptiesTheList() {
        const r = make()
        openTab(r, 1)
        mouseClick(find(r, "clearButton"))
        wait(300)
        mouseClick(find(r, "action0"))
        tryCompare(r.callLog, "count", 0, 2000)
        tryCompare(find(r, "recentsEmpty"), "visible", true, 1000)
        wait(1200)          // the action sheet's spring comes to rest
    }

    function test_missedBadgeShowsUntilRecentsIsOpened() {
        const r = make()
        compare(find(r, "tabBadge1").count, r.callLog.missedCount)
        verify(find(r, "tabBadge1").count > 0)
        openTab(r, 1)
        compare(find(r, "tabBadge1").count, 0)
    }

    // ------------------------------------------------------------------ favorites

    function test_tappingAFavoriteCalls() {
        const r = make()
        const page = find(r, "favoritesPage")
        const row = find(page, "favoriteRow0")
        verify(row)
        const top = row.mapToItem(page, 0, 0).y
        mouseClick(page, 120, top + row.height / 2)
        compare(r.engine.number, r.favorites.get(0).number)
        r.engine.hangup()
    }

    // The delegate currently showing the call / favorite with this key (row indexes go stale).
    function rowFor(page, prefix, key, value) {
        const out = []
        const walk = (it) => {
            if (it.objectName && it.objectName.indexOf(prefix) === 0 && it.objectName !== prefix + "Content" && it.model && it.model[key] === value)
                out.push(it)
            for (let i = 0; i < it.children.length; ++i)
                walk(it.children[i])
        }
        walk(page)
        return out.length ? out[0] : null
    }

    function test_recentsDeletingTwiceRemovesTheRightCalls() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const a = r.callLog.get(0).id, b = r.callLog.get(1).id, c = r.callLog.get(2).id
        const n = r.callLog.count
        rowFor(page, "recentRow", "id", a).trigger("delete")
        wait(50)
        rowFor(page, "recentRow", "id", b).trigger("delete")     // the old index of this row is stale now
        compare(r.callLog.count, n - 2)
        compare(r.callLog.getById(a).id, undefined)
        compare(r.callLog.getById(b).id, undefined)
        compare(r.callLog.getById(c).id, c)
        compare(r.callLog.get(0).id, c)
    }

    function test_recentsDeleteAfterANewCallWasLogged() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        const victim = r.callLog.get(3).id
        const n = r.callLog.count
        r.callLog.add("+1 555 0777", "", "out", 3)             // prepends: every row moves down
        wait(50)
        rowFor(page, "recentRow", "id", victim).trigger("delete")
        compare(r.callLog.count, n)                            // +1 -1
        compare(r.callLog.getById(victim).id, undefined)
        compare(r.callLog.get(0).number, "+1 555 0777")
    }

    function test_recentsDeleteUnderTheMissedFilter() {
        const r = make()
        openTab(r, 1)
        const page = find(r, "recentsPage")
        mouseClick(find(page, "segment1"))
        wait(50)
        const first = page.filter.get(0).id, second = page.filter.get(1).id
        const missed = r.callLog.missedCount
        rowFor(page, "recentRow", "id", first).trigger("delete")
        wait(50)
        rowFor(page, "recentRow", "id", second).trigger("delete")
        compare(r.callLog.missedCount, missed - 2)
        compare(r.callLog.getById(first).id, undefined)
        compare(r.callLog.getById(second).id, undefined)
    }

    function test_favoritesDeletingTwiceRemovesTheRightOnes() {
        const r = make()
        const page = find(r, "favoritesPage")
        const n0 = r.favorites.get(0).number, n1 = r.favorites.get(1).number, n2 = r.favorites.get(2).number
        const n = r.favorites.count
        rowFor(page, "favoriteRow", "number", n0).trigger("remove")
        wait(50)
        rowFor(page, "favoriteRow", "number", n1).trigger("remove")
        compare(r.favorites.count, n - 2)
        verify(!r.favorites.contains(n0))
        verify(!r.favorites.contains(n1))
        verify(r.favorites.contains(n2))
    }

    function test_unavailablePhoneShowsAReasonInsteadOfCalling() {
        const r = make()
        compare(r.engine.available, true)
        compare(r.engine.audioAvailable, true)
        verify(!r.call("*#06#"))                               // service codes are not voice calls
        compare(r.engine.failure !== "", true)
        compare(find(find(r, "callScreen"), "callStatus").text, r.engine.failure)
        tryCompare(r.engine, "state", CallEngine.Idle, 4000)
    }

    function test_favoriteSwipeRemoves() {
        const r = make()
        const n = r.favorites.count
        find(find(r, "favoritesPage"), "favoriteRow0").trigger("remove")
        compare(r.favorites.count, n - 1)
    }

    function test_addFavoriteThroughThePicker() {
        const r = make()
        r.favorites.clear()
        compare(find(r, "favoritesEmpty").visible, true)
        mouseClick(find(r, "addFavoriteButton"))
        wait(900)
        const picker = find(r, "favoritesPicker")
        verify(picker.presented)
        const list = find(picker, "pickerList")
        verify(list.count >= 5)
        // Amir Haddad has one number: added directly
        const row = find(picker, "pickerRow0")
        verify(row)
        mouseClick(row, 100, row.height / 2)
        compare(r.favorites.count, 1)
        compare(r.favorites.get(0).name, "Amir Haddad")
        tryCompare(picker, "presented", false, 2000)
        wait(1200)          // the sheet's spring has to come to rest before the page is destroyed
    }

    // ------------------------------------------------------------------ contacts

    function test_contactsSearchFiltersAndOpensDetail() {
        const r = make()
        openTab(r, 2)
        const page = find(r, "contactsPage")
        const total = r.contacts.count
        verify(total >= 8)
        r.contacts.filter = "ber"           // what the search field reports
        compare(r.contacts.count, 1)         // Jonas Berg
        compare(page.list.count, 1)
        wait(200)
        const row = find(page, "contactRow0")
        compare(row.title, "Jonas Berg")
        mouseClick(row, 150, row.height / 2)
        const stack = find(r, "contactsStack")
        tryCompare(stack, "depth", 2, 3000)
        compare(find(stack.currentPage, "detailName").text, "Jonas Berg")
        r.contacts.filter = ""
        compare(r.contacts.count, total)
        wait(1200)
    }

    function test_searchFieldTypingFilters() {
        const r = make()
        openTab(r, 2)
        const field = find(find(r, "contactsPage"), "contactsSearch")
        verify(field)
        field.textEdited("lena")
        compare(r.contacts.count, 1)
        field.cancelled()
        compare(r.contacts.filter, "")
    }

    function test_unknownNumberDetailOffersFavoriteAndClear() {
        const r = make()
        openTab(r, 1)
        const stack = find(r, "recentsStack")
        r.openDetail(stack, "+1 555 0199", "", "", "Recents")
        tryCompare(stack, "depth", 2, 3000)
        tryCompare(stack, "progress", 1, 3000)
        const d = stack.currentPage
        compare(find(d, "detailName").text, "+1 555 0199")
        const fav = find(d, "favoriteToggle")
        compare(fav.title, "Add to Favorites")
        mouseClick(fav)
        verify(r.favorites.contains("+1 555 0199"))
        compare(fav.title, "Remove from Favorites")
        const n = r.callLog.count
        mouseClick(find(d, "clearHistory"))
        verify(r.callLog.count < n)
        wait(1200)
    }

    // ------------------------------------------------------------------ misc

    function test_tabsSwitchPages() {
        const r = make()
        compare(r.currentTab, 0)
        for (let i = 0; i < 5; ++i) {
            openTab(r, i)
            compare(r.currentTab, i)
        }
        compare(find(r, "voicemailEmpty").visible, true)
        compare(find(r, "keypadPage").visible, false)
        openTab(r, 3)
        compare(find(r, "keypadPage").visible, true)
        compare(find(r, "voicemailStack").visible, false)
    }

    function test_darkSwitchRestylesTheKeys() {
        const r = make()
        openTab(r, 3)
        KitSettings.darkOverride = 0
        wait(50)
        const light = find(find(r, "keypadPage"), "key_1").fill.a
        KitSettings.darkOverride = 1
        wait(50)
        const dark = find(find(r, "keypadPage"), "key_1").fill.a
        verify(dark > light)
        KitSettings.darkOverride = -1
    }
}
