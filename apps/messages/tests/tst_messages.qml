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
    function openThread(h, name) {
        const r = rowNamed(h, name)
        verify(r, "row " + name)
        mouseClick(r)
        tryCompare(h.nav, "depth", 2, 3000)
        tryCompare(h.nav, "progress", 1, 3000)
        wait(100)
        return h.nav.currentPage
    }

    function test_listShowsConversationsPinnedFirst() {
        const h = make()
        const r = rows(h)
        verify(r.length >= 6)
        compare(r[0].name, "Maya Chen")
        compare(r[1].name, "Grandma Rose")
        verify(findChild(h, "unreadDot").visible)
        verify(r[0].snippet.length > 0)
        verify(r[0].timeLabel.length > 0)
        compare(h.service.unreadTotal, 3)
    }

    function test_tapOpensThreadAndMarksRead() {
        const h = make()
        const page = openThread(h, "Priya Nair")
        compare(page.objectName, "threadPage")
        compare(page.title, "Priya Nair")
        compare(page.messages.count, 2)
        compare(h.service.unreadTotal, 1)      // Maya's is still unread
        const bubbles = findAll(page, "bubble", [])
        verify(bubbles.length >= 2)
        // received bubbles sit on the left, sent ones on the right
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
    }

    function test_sendAddsBubbleAndDelivers() {
        const h = make()
        const page = openThread(h, "Maya Chen")
        const before = page.messages.count
        const field = findChild(page, "messageInput")
        verify(field)
        mouseClick(field)
        keyClick("o")
        keyClick("k")
        compare(field.text, "ok")
        mouseClick(findChild(page, "sendButton"))
        compare(field.text, "")
        tryCompare(page.messages, "count", before + 1, 2000)
        const key = page.key
        compare(h.service.threadSize(key), before + 1)
        tryVerify(() => findAll(page, "statusLabel", []).some(l => l.text === "Delivered"), 4000)
        // a sent bubble is on the right half
        const bubbles = findAll(page, "bubble", [])
        const last = bubbles.reduce((a, b) => a.mapToItem(page, 0, 0).y > b.mapToItem(page, 0, 0).y ? a : b)
        verify(last.x > page.width / 2 - 100)
    }

    function test_sendButtonDisabledWhenEmpty() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const before = page.messages.count
        mouseClick(findChild(page, "sendButton"))
        wait(100)
        compare(page.messages.count, before)
        const field = findChild(page, "messageInput")
        mouseClick(field)
        keyClick(" ")
        mouseClick(findChild(page, "sendButton"))   // whitespace only
        compare(page.messages.count, before)
    }

    function test_inputBarGrowsWithText() {
        const h = make()
        const page = openThread(h, "Leo Martins")
        const bar = findChild(page, "inputBar")
        const h0 = bar.height
        const field = findChild(page, "messageInput")
        field.text = "one long line of text that has to wrap onto several lines because the field is narrow and the words keep coming and coming and coming"
        tryVerify(() => bar.height > h0 + 20, 2000)
        field.text = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj"
        wait(500)
        verify(bar.height <= h0 + 22 * 4 + 20)    // capped at five lines
        field.text = ""
        tryCompare(bar, "height", h0, 2000)
    }

    function test_incomingMessageAppearsInOpenThread() {
        const h = make()
        const page = openThread(h, "Jonas Weber")
        const before = page.messages.count
        h.service.simulateIncoming("+15550101", "see you at 6")
        tryCompare(page.messages, "count", before + 1, 2000)
        compare(h.service.notificationCount, 0)
        h.nav.pop()
        tryCompare(h.nav, "depth", 1, 3000)
        compare(rowNamed(h, "Jonas Weber").snippet, "see you at 6")
        compare(rowNamed(h, "Jonas Weber").unread, 0)
    }

    function test_incomingOnListShowsUnreadDot() {
        const h = make()
        const before = h.service.unreadTotal
        h.service.simulateIncoming("+15550101", "ping")
        wait(100)
        compare(h.service.unreadTotal, before + 1)
        compare(rows(h)[2].name, "Jonas Weber")      // freshest unpinned row first
        compare(rows(h)[2].unread, 1)
    }

    function test_longSwipeAsksBeforeDeletingConversation() {
        const h = make()
        const n = rows(h).length
        const r = rowNamed(h, "Sofia Alvarez")
        verify(r)
        const p = r.mapToItem(h, 0, 0)
        const y = p.y + r.height / 2
        mousePress(h, 380, y)
        for (let x = 380; x > 10; x -= 30)
            mouseMove(h, x, y, 90)
        mouseRelease(h, 10, y)
        const alert = findChild(findChild(h, "listPage"), "deleteAlert")
        tryVerify(() => alert.presented, 3000)
        compare(h.service.totalConversations, n)          // nothing is gone yet
        alert.triggered(0)                                // Cancel
        wait(300)
        compare(h.service.totalConversations, n)
        alert.present()
        tryVerify(() => alert.presented, 2000)
        alert.triggered(1)
        tryCompare(h.service, "totalConversations", n - 1, 3000)
        tryVerify(() => rowNamed(h, "Sofia Alvarez") === null, 2000)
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
    }

    function test_linksInBubblesAreMarkedUp() {
        const h = make()
        const page = openThread(h, "+1 555 0177")
        const bubble = findChild(page, "bubbleText")
        verify(bubble)
        wait(200)
        let found = false
        for (const c of page.messages.contentItem.children)
            if (c.objectName !== "" || c.msgId) {
                const t = findChild(c, "bubbleText")
                if (t && t.text.indexOf("<a href=") >= 0)
                    found = true
            }
        verify(found)
    }

    function test_swipeRevealsActionsAndReadToggles() {
        const h = make()
        const r = rowNamed(h, "Priya Nair")
        const p = r.mapToItem(h, 0, 0)
        const y = p.y + r.height / 2
        mousePress(h, 380, y)
        for (let x = 380; x > 270; x -= 20)
            mouseMove(h, x, y, 90)
        mouseRelease(h, 270, y)
        wait(500)
        // the second action ("Read") sits at the right edge
        mouseClick(h, 393 - 30, y)
        tryCompare(h.service, "unreadTotal", 1, 2000)
    }

    function test_searchFiltersConversations() {
        const h = make()
        const all = rows(h).length
        const field = findChild(h, "searchInput")
        verify(field)
        mouseClick(field)
        keyClick("l")
        keyClick("e")
        keyClick("m")
        keyClick("o")
        keyClick("n")
        wait(300)
        compare(h.service.filter, "lemon")
        wait(200)
        compare(rows(h).length, 1)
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
        tryCompare(page.messages, "count", before - 1, 2000)
    }

    function test_threadMenuDeleteConversationGoesBack() {
        const h = make()
        const page = openThread(h, "Sofia Alvarez")
        const n = h.service.totalConversations
        mouseClick(findChild(page, "threadMenuButton"))
        const sheet = findChild(page, "threadActions")
        tryVerify(() => sheet.presented, 2000)
        sheet.triggered(2)                      // "Delete Conversation" asks for confirmation
        const alert = findChild(page, "deleteAlert")
        tryVerify(() => alert.presented, 2000)
        alert.triggered(1)
        tryCompare(h.nav, "depth", 1, 3000)
        tryCompare(h.service, "totalConversations", n - 1, 2000)
    }
}
