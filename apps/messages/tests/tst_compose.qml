import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Messages

// Compose flow (spec 5.4): recipient tokens from contacts or raw numbers, the existing thread,
// sending from the sheet into the thread.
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

    function openCompose(h) {
        mouseClick(findChild(h, "composeButton"))
        const sheet = findChild(h, "composeSheet")
        tryVerify(() => sheet.presented, 2000)
        wait(600)
        return sheet
    }

    // M-4: picking a suggestion makes a token; the existing thread shows below; Send lands there.
    function test_composeResolvesContactsAndSendsIntoThread() {
        const h = make()
        const sheet = openCompose(h)
        const field = findChild(sheet, "toField")
        verify(field.activeFocus)
        field.text = "weber"
        wait(150)
        const results = findAll(sheet, "recipientRow", [])
        compare(results.length, 2)              // Jonas Weber has two numbers; mobile first
        mouseClick(results[0])
        compare(sheet.tokens.length, 1)
        compare(sheet.tokens[0].name, "Jonas Weber")
        verify(findChild(sheet, "token0").visible)
        compare(field.text, "")
        tryVerify(() => findChild(sheet, "composeThread").visible, 2000)     // the history with Jonas
        verify(findChild(sheet, "composeThread").count > 0)
        const before = h.service.threadSize("+15550101")
        sheet.messageField.text = "on my way"
        const send = findChild(sheet.messageField, "sendButton")
        tryVerify(() => send.visible && send.opacity > 0.9, 2000)
        mouseClick(send)
        tryVerify(() => !sheet.presented, 2000)
        tryCompare(h.nav, "depth", 2, 3000)
        compare(h.nav.currentPage.key, "+15550101")
        compare(h.service.threadSize("+15550101"), before + 1)
    }

    function test_composeAcceptsRawNumber() {
        const h = make()
        const sheet = openCompose(h)
        const field = findChild(sheet, "toField")
        field.text = "+49 170 5550123"
        wait(150)
        const results = findAll(sheet, "recipientRow", [])
        compare(results.length, 1)
        verify(results[0].modelData.send)
        compare(results[0].modelData.number, "+491705550123")
        keyClick(Qt.Key_Return)                   // Return commits the typed number
        compare(sheet.tokens.length, 1)
        verify(sheet.tokens[0].valid)
        compare(sheet.tokens[0].number, "+491705550123")
        verify(!findChild(sheet, "composeThread").visible)            // nothing with them yet
        sheet.messageField.text = "hello"
        sheet.messageField.submit()
        tryCompare(h.nav, "depth", 2, 3000)
        compare(h.nav.currentPage.key, "+491705550123")
        tryCompare(h.nav.currentPage.messages, "count", 1, 2000)
    }

    // "," and ";" commit too; Backspace on an empty field selects the last token, then removes it.
    function test_tokensCommitAndBackspaceRemoves() {
        const h = make()
        const sheet = openCompose(h)
        const field = findChild(sheet, "toField")
        mouseClick(field)
        for (const c of "nair,")
            keyClick(c)
        compare(sheet.tokens.length, 1)
        compare(sheet.tokens[0].name, "Priya Nair")
        field.forceActiveFocus()
        for (const c of "+15550101;")
            keyClick(c)
        compare(sheet.tokens.length, 2)
        verify(findChild(sheet, "groupNote").visible)               // groups are not supported yet
        verify(!sheet.messageField.enabledSend)
        field.forceActiveFocus()
        keyClick(Qt.Key_Backspace)
        compare(sheet.selectedToken, 1)
        compare(sheet.tokens.length, 2)
        keyClick(Qt.Key_Backspace)
        compare(sheet.tokens.length, 1)
        verify(!findChild(sheet, "groupNote").visible)
        // a word that is no contact and no number becomes an invalid (red) token
        field.forceActiveFocus()
        for (const c of "zzqx;")
            keyClick(c)
        compare(sheet.tokens.length, 2)
        verify(!sheet.tokens[1].valid)
        sheet.dismiss()
        tryVerify(() => !sheet.presented, 2000)
        compare(sheet.tokens.length, 0)
    }

    // M-7 acceptance: "Maya", Return -> one token; Backspace twice removes it.
    function test_nameReturnMakesOneTokenAndBackspaceTwiceRemovesIt() {
        const h = make()
        const sheet = openCompose(h)
        const field = findChild(sheet, "toField")
        mouseClick(field)
        for (const c of "Maya")
            keyClick(c)
        const rows = findAll(sheet, "recipientRow", [])
        verify(rows.length >= 1)
        verify(rows[0].modelData.number.indexOf(" ") > 0)         // formatted numbers in suggestions
        keyClick(Qt.Key_Return)
        compare(sheet.tokens.length, 1)
        compare(sheet.tokens[0].name, "Maya Chen")
        field.forceActiveFocus()
        keyClick(Qt.Key_Backspace)
        compare(sheet.tokens.length, 1)
        compare(sheet.selectedToken, 0)
        keyClick(Qt.Key_Backspace)
        compare(sheet.tokens.length, 0)
    }

    function test_plusListsAllContacts() {
        const h = make()
        const sheet = openCompose(h)
        compare(findAll(sheet, "recipientRow", []).length, 0)
        mouseClick(findChild(sheet, "composeAddContact"))
        tryVerify(() => findAll(sheet, "recipientRow", []).length >= 40, 2000)
        const first = findAll(sheet, "recipientRow", [])[0]
        mouseClick(first)
        compare(sheet.tokens.length, 1)
        compare(findAll(sheet, "recipientRow", []).length, 0)
    }
}
