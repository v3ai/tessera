import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Calendar

// Tests exercise behaviour: simulate touches, assert state. Warnings fail the test.
TestCase {
    id: tc
    name: "Calendar"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { HomePage { } }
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

    function test_plusButtonCountsAndDetailPushes() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(200)               // first polish pass
        compare(nav.depth, 1)
        const plus = findChild(nav, "addButton")
        verify(plus)
        mouseClick(plus)
        mouseClick(plus)
        compare(findChild(nav, "tapsRow").value, "2")

        mouseClick(findChild(nav, "detailRow"))
        compare(nav.depth, 2)
        tryCompare(nav, "progress", 1, 3000)
        nav.pop()
        tryCompare(nav, "depth", 1, 3000)
    }
}
