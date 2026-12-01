import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Messages

// UI behaviour of Messages on the mock backend: list, thread, sending, swipe, search, compose,
// bubble menu. Every test builds a fresh service (in memory, seeded) and a stack.
TestCase {
    id: tc
    name: "Messages"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: harness
        Item {
            id: h
            width: 393
            height: 807
            property alias service: svc
            property alias nav: nav
            MessagesService {
                id: svc
                mock: true
            }
            NavigationStack {
                id: nav
                anchors.fill: parent
                initialItem: Component { ConversationListPage { service: svc } }
            }
        }
    }

    function cleanup() { wait(150) }   // let springs and overlays settle between tests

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
        if (item.objectName === name)
            out.push(item)
        for (let i = 0; i < item.children.length; ++i)
            findAll(item.children[i], name, out)
        return out
    }
    function rows(h) { return findAll(h, "conversationRow", []).sort((a, b) => a.mapToItem(h, 0, 0).y - b.mapToItem(h, 0, 0).y) }
    function rowNamed(h, name) {
        for (const r of rows(h))
            if (r.name === name)
                return r
        return null
    }
    function make() {
        const h = createTemporaryObject(harness, tc)
        verify(h)
        wait(250)
        return h
    }
    function listPage(h) { return findChild(h, "listPage") }
    function settle(h) {
        tryCompare(h.nav, "progress", 1, 3000)
        wait(100)
        return h.nav.currentPage
    }
    function delegates(page) {
        const out = []
        for (const c of page.messages.contentItem.children)
            if (c.msgId !== undefined && c.visible)
                out.push(c)
        return out.sort((a, b) => a.y - b.y)
    }
    function swipeRowOf(row) {
        let p = row.parent
        while (p && p.leadingActions === undefined)
            p = p.parent
        return p
    }
    function drag(item, x0, y0, x1, y1, release) {
        mousePress(item, x0, y0)
        const n = 10
        for (let i = 1; i <= n; ++i)
            mouseMove(item, x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, 16)
        if (release !== false)
            mouseRelease(item, x1, y1)
    }
    function openThread(h, name) {
        const r = rowNamed(h, name)
        if (r) {
            mouseClick(r)
        } else {                                  // pinned: a cell of the grid
            const pins = h.service.pinnedConversations
            const i = pins.findIndex(p => p.name === name)
            verify(i >= 0, "row " + name)
            mouseClick(findChild(h, "pinnedCell" + i))
        }
        tryCompare(h.nav, "depth", 2, 3000)
        tryCompare(h.nav, "progress", 1, 3000)
        wait(100)
        return h.nav.currentPage
    }

    // 5.2: pinned conversations sit in the grid above the search results; the list holds the rest.
    function test_listShowsPinnedGridAndRows() {
        const h = make()
        const grid = findChild(h, "pinnedGrid")
        verify(grid)
        compare(grid.count, 2)
        verify(findChild(grid, "pinnedUnread").visible)      // Maya's unread dot on her avatar
        const r = rows(h)
        verify(r.length >= 4)
        verify(rowNamed(h, "Maya Chen") === null)
        compare(r[0].name, "Leo Martins")
        verify(findChild(rowNamed(h, "Priya Nair"), "unreadDot").visible)
        verify(!findChild(r[0], "unreadDot").visible)
        verify(r[0].snippet.length > 0)
        verify(r[0].timeLabel.length > 0)
        compare(String(findChild(r[0], "convTime").color), String(KitTheme.secondaryLabel))
        compare(h.service.unreadTotal, 3)
    }

    function test_pinnedCellOpensThread() {
        const h = make()
        mouseClick(findChild(h, "pinnedCell0"))
        tryCompare(h.nav, "depth", 2, 3000)
        const page = settle(h)
        compare(page.objectName, "threadPage")
        compare(page.displayName, "Maya Chen")
    }

    function test_tapOpensThreadAndMarksRead() {
        const h = make()
        const page = openThread(h, "Priya Nair")
        compare(page.objectName, "threadPage")
        compare(page.displayName, "Priya Nair")
        compare(findChild(page, "threadName").text, "Priya Nair")
        verify(findChild(page, "threadAvatar"))
        verify(findChild(page, "threadCallButton").visible)
        compare(page.messages.count, 2)
        compare(h.service.unreadTotal, 1)      // Maya's is still unread
        compare(findChild(page, "threadBack").text, "1")      // the other unread conversation
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
    }

    function test_headerOpensDetailsAndCallUsesTel() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        mouseClick(findChild(page, "threadCallButton"))
        compare(h.service.lastOpened, "tel:+15550101?call=1")
        mouseClick(findChild(page, "threadHeaderTap"))
        tryCompare(h.nav, "depth", 3, 3000)
        const details = settle(h)
        compare(details.objectName, "detailsPage")
        compare(findChild(details, "detailsName").text, "Jonas Weber")
        mouseClick(findChild(details, "detailsInfo"))
        verify(h.service.lastOpened.indexOf("x-tessera-contact:mock-jonasw") === 0, h.service.lastOpened)
    }

    function test_sendAddsGreenBubbleAndDelivers() {
        const h = make()
        const page = openThread(h, "Maya Chen")
        const before = page.messages.count
        const field = findChild(page, "messageInput")
        const send = findChild(page, "sendButton")
        verify(!send.visible)                   // nothing to send yet
        compare(findChild(page, "inputPlaceholder").text, "Text Message")
        mouseClick(field)
        keyClick("o")
        keyClick("k")
        compare(field.text, "ok")
        tryVerify(() => send.visible && send.opacity > 0.9, 2000)
        mouseClick(send)
        compare(field.text, "")
        tryCompare(page.messages, "count", before + 1, 2000)
        compare(h.service.threadSize(page.key), before + 1)
        tryVerify(() => findAll(page, "statusLabel", []).some(l => l.visible && l.text === "Delivered"), 4000)
        const d = delegates(page)
        const last = d[d.length - 1]
        verify(last.outgoing)
        verify(Qt.colorEqual(findChild(last, "bubbleFill").color, MessagesTokens.outgoingBubble))
        verify(last.bubble.x > page.width / 2 - 100)
    }

    function test_whitespaceIsNotSent() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const before = page.messages.count
        const field = findChild(page, "messageInput")
        mouseClick(field)
        keyClick(" ")
        verify(!page.input.hasText)
        page.input.submit()
        compare(page.messages.count, before)
    }

    function test_ctrlReturnSendsAndReturnBreaksLines() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const before = page.messages.count
        const field = findChild(page, "messageInput")
        mouseClick(field)
        keyClick("a")
        keyClick(Qt.Key_Return)
        keyClick("b")
        compare(field.text, "a\nb")
        keyClick(Qt.Key_Return, Qt.ControlModifier)
        tryCompare(page.messages, "count", before + 1, 2000)
        compare(field.text, "")
    }

    // B9: the padding around the field focuses it too.
    function test_inputBandFocusesField() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const field = findChild(page, "messageInput")
        verify(!field.activeFocus)
        const bar = findChild(page, "inputBar")
        const band = findChild(bar, "inputBand")
        mouseClick(bar, bar.width / 2, 3)          // above the field, inside the band
        tryVerify(() => field.activeFocus, 1000)
    }

    function test_inputBarGrowsUpToSixLines() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const bar = findChild(page, "inputBar")
        const h0 = bar.height
        const field = findChild(page, "messageInput")
        field.text = "one long line of text that has to wrap onto several lines because the field is narrow and the words keep coming and coming and coming"
        tryVerify(() => bar.height > h0 + 20, 2000)
        field.text = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj"
        wait(600)
        verify(bar.height <= h0 + bar.lineHeight * 5 + 4, bar.height + " vs " + h0)
        verify(bar.height >= h0 + bar.lineHeight * 4, bar.height + " vs " + h0)
        field.text = ""
        tryCompare(bar, "height", h0, 2000)
    }

    // Tails only on the last bubble of a run (same sender, close in time).
    function test_tailOnlyOnTheLastBubbleOfARun() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        const before = page.messages.count
        h.service.simulateIncoming("+15550101", "one")
        h.service.simulateIncoming("+15550101", "two")
        tryCompare(page.messages, "count", before + 2, 2000)
        wait(300)
        const d = delegates(page)
        const a = d[d.length - 2], b = d[d.length - 1]
        compare(a.text, "one")
        verify(!a.endsRun)
        verify(!findChild(a, "bubbleTail").visible)
        verify(b.endsRun)
        verify(findChild(b, "bubbleTail").visible)
        verify(!a.outgoing)
        verify(Qt.colorEqual(findChild(a, "bubbleFill").color, MessagesTokens.incomingBubble))
    }

    function test_emojiOnlyMessagesAreLarge() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        const before = page.messages.count
        h.service.simulateIncoming("+15550101", "\u{1F44D}\u{1F44D}")
        tryCompare(page.messages, "count", before + 1, 2000)
        wait(200)
        const d = delegates(page)
        const last = d[d.length - 1]
        verify(last.emojiOnly)
        verify(findChild(last, "emojiText").visible)
        verify(!findChild(last, "bubbleFill").visible)
        verify(!d[0].emojiOnly)
    }

    // B7: a horizontal drag slides the bubbles and reveals the times; release springs back.
    function test_dragRevealsMessageTimes() {
        const h = make()
        const page = openThread(h, "Maya Chen")
        const list = findChild(page, "messageList")
        drag(list, 300, 400, 160, 402, false)
        tryVerify(() => page.reveal > 40, 1000)
        verify(page.reveal < 120)                     // rubber band past 64 pt
        const t = findChild(page, "timeLabel0")
        verify(t && t.opacity > 0.9)                 // fully shown from 64 pt on
        mouseRelease(list, 160, 402)
        tryVerify(() => page.reveal < 0.5, 2000)
    }

    function test_incomingMessageAppearsInOpenThread() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        const before = page.messages.count
        h.service.simulateIncoming("+15550101", "see you at 6")
        tryCompare(page.messages, "count", before + 1, 2000)
        compare(h.service.notificationCount, 0)
        verify(!page.newBelow)                       // at the bottom: no pill
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
        compare(rowNamed(h, "Jonas Weber").snippet, "see you at 6")
        compare(rowNamed(h, "Jonas Weber").unread, 0)
    }

    function test_newMessagePillWhenScrolledUp() {
        const h = make()
        for (let i = 0; i < 24; ++i)
            h.service.simulateIncoming("+15550101", "filler line number " + i)
        const page = openThread(h, "Jonas Weber")
        const list = page.messages
        tryVerify(() => list.atEnd, 2000)
        list.stick = false
        list.positionViewAtBeginning()
        wait(100)
        verify(!list.atEnd)
        h.service.simulateIncoming("+15550101", "are you there?")
        tryVerify(() => page.newBelow, 2000)
        const pill = findChild(page, "newMessagePill")
        tryVerify(() => pill.visible && pill.opacity > 0.9, 2000)
        mouseClick(pill)
        tryVerify(() => !page.newBelow, 2000)
        tryVerify(() => list.atEnd, 3000)
    }

    // M-5: leaving a thread keeps the unsent text; the row shows it, reopening restores it.
    function test_draftIsKeptAndRestored() {
        const h = make()
        let page = openThread(h, "Leo Martins")
        mouseClick(findChild(page, "messageInput"))
        for (const c of "later")
            keyClick(c)
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
        wait(200)
        compare(rowNamed(h, "Leo Martins").draft, "later")
        verify(findChild(rowNamed(h, "Leo Martins"), "convSnippet").text.indexOf("Draft:") >= 0)
        page = openThread(h, "Leo Martins")
        compare(findChild(page, "messageInput").text, "later")
        page.input.text = ""
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
        wait(200)
        compare(rowNamed(h, "Leo Martins").draft, "")
    }

    // 2.6: sms: links open the thread with the body prefilled.
    function test_smsUriOpensThreadWithBody() {
        const h = make()
        listPage(h).openUri("sms:+15550100?body=Hi")
        tryCompare(h.nav, "depth", 2, 3000)
        const page = settle(h)
        compare(page.key, h.service.keyFor("+15550100"))
        compare(findChild(page, "messageInput").text, "Hi")
        tryVerify(() => findChild(page, "messageInput").activeFocus, 1000)
        // the same thread again: reused, body replaced
        listPage(h).openUri("sms:+15550100?body=Again")
        wait(200)
        compare(h.nav.depth, 2)
        compare(findChild(h.nav.currentPage, "messageInput").text, "Again")
        // --conversation=<key> from a notification
        listPage(h).openUri("--conversation=" + h.service.keyFor("+15550101"))
        tryVerify(() => h.nav.currentPage.key === h.service.keyFor("+15550101"), 3000)
        compare(h.nav.depth, 2)
    }

    function test_smsUriWithSeveralNumbersOpensCompose() {
        const h = make()
        listPage(h).openUri("sms:+15550100,+15550101?body=Hey")
        const sheet = findChild(h, "composeSheet")
        tryVerify(() => sheet.presented, 2000)
        compare(sheet.tokens.length, 2)
        verify(findChild(sheet, "groupNote").visible)
        compare(sheet.messageField.text, "Hey")
        verify(!sheet.messageField.canSend)
        sheet.dismiss()
        tryVerify(() => !sheet.presented, 2000)
    }

    function test_failedMessageOffersTryAgain() {
        const h = make()
        listPage(h).openUri("sms:+15550000")             // numbers ending 0000 fail in mock mode
        tryCompare(h.nav, "depth", 2, 3000)
        const page = settle(h)
        page.input.text = "nope"
        page.input.submit()
        const badge = () => findAll(page, "failedBadge", []).find(b => b.visible)
        tryVerify(() => badge() !== undefined, 4000)
        tryVerify(() => findAll(page, "statusLabel", []).some(l => l.visible && l.text === "Not Delivered"), 2000)
        mouseClick(badge())
        const sheet = findChild(page, "failedSheet")
        tryVerify(() => sheet.presented, 2000)
        sheet.triggered(0)                              // Try Again
        tryVerify(() => findAll(page, "statusLabel", []).some(l => l.visible && l.text === "Sending…"), 2000)
    }

    function test_fullSwipeAsksBeforeDeletingConversation() {
        const h = make()
        const n = h.service.totalConversations
        const r = rowNamed(h, "Sofia Alvarez")
        verify(r)
        const y = r.mapToItem(h, 0, 0).y + r.height / 2
        drag(h, 380, y, 20, y)
        const sheet = findChild(listPage(h), "deleteSheet")
        tryVerify(() => sheet.presented, 3000)
        compare(h.service.totalConversations, n)          // nothing is gone yet
        sheet.dismiss()
        tryVerify(() => !sheet.presented, 2000)
        compare(h.service.totalConversations, n)
        sheet.present()
        tryVerify(() => sheet.presented, 2000)
        sheet.triggered(0)
        tryCompare(h.service, "totalConversations", n - 1, 3000)
        tryVerify(() => rowNamed(h, "Sofia Alvarez") === null, 2000)
    }

    // Leading swipe: read / unread. Trailing: Hide Alerts shows the crossed bell.
    function test_swipeActionsToggleReadAndAlerts() {
        const h = make()
        let r = rowNamed(h, "Priya Nair")
        let y = r.mapToItem(h, 0, 0).y + r.height / 2
        drag(h, 30, y, 130, y)
        const swipe = swipeRowOf(r)
        tryVerify(() => swipe.offset > 60, 2000)
        const unread = h.service.unreadTotal
        mouseClick(findChild(swipe, "swipeAction_read"))
        tryCompare(h.service, "unreadTotal", unread - 2, 2000)      // Priya had two

        r = rowNamed(h, "Leo Martins")
        y = r.mapToItem(h, 0, 0).y + r.height / 2
        drag(h, 380, y, 250, y)
        const s2 = swipeRowOf(r)
        tryVerify(() => s2.offset < -100, 2000)
        mouseClick(findChild(s2, "swipeAction_alerts"))
        tryVerify(() => h.service.isMuted(h.service.keyFor("+15550104")), 2000)
        tryVerify(() => findChild(rowNamed(h, "Leo Martins"), "mutedIcon").visible, 2000)
    }

    // Long press: a context menu with a preview of the conversation; Pin moves it to the grid.
    function test_contextMenuPinsConversation() {
        const h = make()
        const r = rowNamed(h, "Leo Martins")
        mousePress(r, 150, 30)
        wait(900)
        mouseRelease(r, 150, 30)
        const menu = findChild(listPage(h), "contextMenu")
        tryVerify(() => menu.presented, 2000)
        verify(findChild(menu, "menuPreview"))
        compare(listPage(h).menuPreview.length, 1)
        menu.triggered(0)                                 // Pin
        const grid = findChild(h, "pinnedGrid")
        tryCompare(grid, "count", 3, 2000)
        tryVerify(() => rowNamed(h, "Leo Martins") === null, 2000)
    }

    function test_alphanumericSenderCannotBeRepliedTo() {
        const h = make()
        h.service.simulateIncoming("BANK", "Your code is 123456")
        wait(300)
        const page = openThread(h, "BANK")
        verify(page)
        verify(!page.canReply)
        verify(findChild(page, "inputNote").visible)
        verify(!findChild(page, "inputField").visible)
        verify(!findChild(page, "threadCallButton").visible)
        verify(findChild(page, "unknownAvatar"))
    }

    function test_linksInBubblesAreMarkedUp() {
        const h = make()
        const page = openThread(h, "+1 555 0177")
        wait(200)
        verify(delegates(page).some(d => findChild(d, "bubbleText").text.indexOf("<a href=\"https://") >= 0))
    }

    // M-7: conversations matching by name, then a "Messages" section of matching texts.
    function test_searchSplitsConversationsAndMessages() {
        const h = make()
        const all = rows(h).length
        const field = findChild(h, "searchInput")
        verify(field)
        mouseClick(field)
        for (const c of "lemon")
            keyClick(c)
        wait(300)
        compare(h.service.filter, "lemon")
        compare(rows(h).length, 0)
        const hit = findChild(h, "messageResult0")
        verify(hit && hit.visible)
        verify(findChild(hit, "messageResultSnippet").text.indexOf("<b>") >= 0)
        verify(!findChild(h, "emptyState").visible)
        mouseClick(hit)
        tryCompare(h.nav, "depth", 2, 3000)
        const page = settle(h)
        compare(page.key, h.service.keyFor("+15550103"))
        verify(page.focusId !== "")
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
        h.service.filter = "rose"
        wait(200)
        compare(rows(h).length, 1)                         // pinned ones are searchable too
        compare(rows(h)[0].name, "Grandma Rose")
        h.service.filter = "zzzz"
        wait(200)
        compare(rows(h).length, 0)
        verify(findChild(h, "emptyState").visible)
        h.service.filter = ""
        wait(200)
        compare(rows(h).length, all)
    }

    function test_bubbleLongPressMenuDeletesMessage() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        const before = page.messages.count
        const bubbles = findAll(page, "bubble", [])
        verify(bubbles.length > 0)
        mousePress(bubbles[0], 20, 10)
        wait(900)
        mouseRelease(bubbles[0], 20, 10)
        const menu = findChild(page, "bubbleMenu")
        tryVerify(() => menu.presented, 2000)
        wait(500)
        const del = findChild(menu, "menuItem1")
        verify(del)
        mouseClick(del)
        const sheet = findChild(page, "deleteMessageSheet")
        tryVerify(() => sheet.presented, 2000)
        compare(page.messages.count, before)
        sheet.triggered(0)
        tryCompare(page.messages, "count", before - 1, 2000)
    }

    function test_detailsDeleteConversationGoesBack() {
        const h = make()
        const page = openThread(h, "Sofia Alvarez")
        const n = h.service.totalConversations
        mouseClick(findChild(page, "threadHeaderTap"))
        tryCompare(h.nav, "depth", 3, 3000)
        const details = settle(h)
        mouseClick(findChild(details, "deleteConversationRow"))
        const sheet = findChild(details, "deleteConversationSheet")
        tryVerify(() => sheet.presented, 2000)
        sheet.triggered(0)
        tryCompare(h.nav, "depth", 1, 3000)
        tryCompare(h.service, "totalConversations", n - 1, 2000)
    }

    function test_detailsTogglesMuteAndPin() {
        const h = make()
        const page = openThread(h, "Sofia Alvarez")
        const key = page.key
        mouseClick(findChild(page, "threadHeaderTap"))
        tryCompare(h.nav, "depth", 3, 3000)
        const details = settle(h)
        findChild(details, "hideAlertsRow").toggled(true)
        verify(h.service.isMuted(key))
        findChild(details, "pinRow").toggled(true)
        verify(h.service.isPinned(key))
    }
}
