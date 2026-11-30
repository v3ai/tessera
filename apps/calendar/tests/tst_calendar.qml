import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Calendar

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
            initialItem: Component { CalendarPage { } }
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
    function test_loads() {
        const nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(300)
        verify(findChild(nav, "monthView"))
    }
}
