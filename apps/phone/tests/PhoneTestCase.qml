import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Phone

// Shared setup for the phone tests: a fresh PhoneRoot per test (make()), lookup by objectName
// (find()), touch helpers, and teardown that waits for the call screen and springs to rest.
TestCase {
    id: tc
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
        if (!item)
            return null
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
    function init() {
        KitHaptics.reset()
    }
    function cleanup() {
        if (current) {
            const screen = find(current, "callScreen")
            current.engine.hangup()
            tryVerify(() => !current.engine.present && !screen.moving, 5000)
            current = null
        }
        wait(50)
    }
    function make() {
        const r = createTemporaryObject(rootComp, tc)
        verify(r)
        r.engine.mockDelay = 20
        current = r
        wait(80)            // first polish pass
        // The tabs that are not on screen are built one by one after the first frame.
        tryCompare(r, "_built", 4, 5000)
        return r
    }
    function openTab(r, i) {
        mouseClick(find(r, "tab" + i))
        wait(200)
    }
    function key(r, d) {
        mouseClick(find(find(r, "keypadPage"), "key_" + d))
    }
    function typeNumber(r, s) {
        for (const d of s)
            key(r, d)
    }
    function keypad(r) { return find(r, "keypadPage") }
    function longPress(item, ms) {
        mousePress(item, item.width / 2, item.height / 2)
        wait(ms)
        mouseRelease(item, item.width / 2, item.height / 2)
    }
    function settle(r) { wait(600) }    // overlays and pushes come to rest
    function pushed(stackName, r) {
        const stack = find(r, stackName)
        tryCompare(stack, "depth", 2, 3000 * KitSettings.timeoutScale)
        tryCompare(stack, "progress", 1, 3000 * KitSettings.timeoutScale)
        return stack.currentPage
    }
    // The view has every delegate it wants (rows on screen and in its cache buffer), so no row is
    // still being created in the background. A filter that resets the model while one is would
    // make the view cancel it by its old index: "DelegateModel::cancel: index out range".
    function listFilled(view) {
        let last = -1
        for (let i = 0; i < view.count; ++i) {
            if (view.itemAtIndex(i))
                last = i
        }
        if (last === view.count - 1)
            return true
        const item = view.itemAtIndex(last)
        return item !== null && item.y + item.height > view.contentY + view.height + view.cacheBuffer
    }
    // The Recents delegate currently showing the row with this number (row indexes go stale).
    function recentRow(page, number) {
        const list = find(page, "recentsList")
        for (let i = 0; i < page.filter.count; ++i) {
            if (page.filter.get(i).number === number) {
                list.positionViewAtIndex(i, ListView.Contain)
                return list.itemAtIndex(i)
            }
        }
        return null
    }
}
