import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Messages

// Compose flow: recipient field resolving contacts, raw numbers, opening the new thread.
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

    function test_composeResolvesContactsAndOpensThread() {
        const h = make()
        mouseClick(findChild(h, "composeButton"))
        const sheet = findChild(h, "composeSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(600)
        const field = findChild(sheet, "toField")
        verify(field)
        field.text = "weber"
        wait(150)
        const results = findAll(sheet, "recipientRow", [])
        compare(results.length, 2)              // Jonas Weber has two numbers; mobile first
        mouseClick(results[0])
        tryCompare(h.nav, "depth", 2, 3000)
        compare(h.nav.currentPage.key, "+15550101")
        tryVerify(() => !sheet.presented, 2000)
    }

    function test_composeAcceptsRawNumber() {
        const h = make()
        mouseClick(findChild(h, "composeButton"))
        const sheet = findChild(h, "composeSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(600)
        const field = findChild(sheet, "toField")
        field.text = "+49 170 5550123"
        wait(150)
        const results = findAll(sheet, "recipientRow", [])
        compare(results.length, 1)
        compare(results[0].modelData.number, "+49 170 5550123")
        mouseClick(results[0])
        tryCompare(h.nav, "depth", 2, 3000)
        compare(h.nav.currentPage.key, "+491705550123")
        compare(h.nav.currentPage.messages.count, 0)
        verify(findChild(h.nav.currentPage, "emptyThread").visible)
    }
}
