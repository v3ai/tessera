import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitMenus"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.darkOverride = -1
        KitSettings.reduceMotionOverride = 0
        KitHaptics.reset()
    }
    function cleanup() {
        KitSettings.reduceMotionOverride = -1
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
    function sceneRect(item) {
        return item.mapToItem(null, 0, 0, item.width, item.height)
    }
    function settle(menu) {
        tryVerify(() => !menu.presented || Math.abs(menu.card.progress - 1) < 0.01, 2000)
        wait(50)
    }

    Component {
        id: scene
        Item {
            id: sceneRoot
            width: 393
            height: 807
            property alias button: btn
            property alias menu: m
            property alias other: other
            property int otherClicks: 0
            property var chosen: []
            KitButton { id: other; x: 250; y: 400; text: "Other"; style: "gray"; size: "small"; onClicked: parent.otherClicks++ }
            KitButton { id: btn; x: 20; y: 100; text: "Sort"; style: "gray"; size: "medium"; menu: m }
            Menu {
                id: m
                anchors.fill: parent
                items: [{ text: "Name", checked: true }, { text: "Date modified", checked: false },
                        { inline: true, children: [{ text: "Show hidden", checked: false, keepsOpen: true }] },
                        { text: "More", children: [{ text: "Size" }, { text: "Kind" }] },
                        { text: "Delete all", icon: "trash", destructive: true }]
                onTriggered: (item, index) => sceneRoot.chosen.push(item.text)
            }
        }
    }

    function test_menuOpensBelowButton() {
        const s = createTemporaryObject(scene, tc)
        let clicks = 0
        s.button.clicked.connect(() => clicks++)
        mouseClick(s.button)
        verify(s.menu.presented)
        compare(clicks, 0)                          // a menu button opens its menu instead
        verify(s.button.pressed)                    // and looks pressed while it is open
        settle(s.menu)
        verify(!s.menu.above)
        const b = sceneRect(s.button), c = sceneRect(s.menu.card)
        fuzzyCompare(c.y, b.y + b.height + 8, 1)
        fuzzyCompare(c.x, b.x, 1)                   // leading third: leading edges aligned
        verify(sceneRect(find(s.menu, "menuItem0")).y < sceneRect(find(s.menu, "menuItem1")).y)
        verify(c.width >= 180 && c.width <= 280)
    }

    function test_menuOpensAboveAndReverses() {
        const s = createTemporaryObject(scene, tc)
        s.button.y = 700
        s.button.x = 300
        mouseClick(s.button)
        settle(s.menu)
        verify(s.menu.above)
        const b = sceneRect(s.button), c = sceneRect(s.menu.card)
        fuzzyCompare(c.y + c.height, b.y - 8, 1)
        fuzzyCompare(c.x + c.width, b.x + b.width, 1)   // trailing third: trailing edges aligned
        // the first item stays nearest the finger
        verify(sceneRect(find(s.menu, "menuItem0")).y > sceneRect(find(s.menu, "menuItem4")).y)
        s.menu.close()
        tryCompare(s.menu, "visible", false, 2000)
        s.menu.preserveOrder = true
        mouseClick(s.button)
        settle(s.menu)
        verify(sceneRect(find(s.menu, "menuItem0")).y < sceneRect(find(s.menu, "menuItem4")).y)
    }

    function test_menuScrubFromButton() {
        const s = createTemporaryObject(scene, tc)
        const b = sceneRect(s.button)
        const x = b.x + b.width / 2
        mousePress(tc, x, b.y + b.height / 2)
        mouseMove(tc, x, b.y + b.height / 2 + 12, 20)       // 10 pt: opens at once for scrubbing
        verify(s.menu.presented)
        compare(KitHaptics.lastEvent, "impact-light")
        settle(s.menu)
        const r0 = sceneRect(find(s.menu, "menuItem0"))
        const r1 = sceneRect(find(s.menu, "menuItem1"))
        mouseMove(tc, x, r0.y + r0.height / 2, 20)
        compare(s.menu.panel.highlighted, 0)
        wait(50)
        mouseMove(tc, x, r1.y + r1.height / 2, 20)
        compare(s.menu.panel.highlighted, 1)
        compare(KitHaptics.lastEvent, "selection")
        mouseRelease(tc, x, r1.y + r1.height / 2)
        compare(s.chosen, ["Date modified"])
        verify(!s.menu.presented)
        // release outside the menu keeps it open with nothing chosen
        tryCompare(s.menu, "visible", false, 2000)
        mousePress(tc, x, b.y + b.height / 2)
        mouseMove(tc, x, b.y + b.height / 2 + 12, 20)
        mouseMove(tc, 380, 760, 20)
        mouseRelease(tc, 380, 760)
        verify(s.menu.presented)
        compare(s.menu.panel.highlighted, -1)
        compare(s.chosen.length, 1)
    }

    function test_menuTapOutsideSwallowed() {
        const s = createTemporaryObject(scene, tc)
        mouseClick(s.button)
        settle(s.menu)
        mouseClick(s.other)                          // outside: closes, never reaches the button below
        verify(!s.menu.presented)
        compare(s.otherClicks, 0)
        compare(s.chosen.length, 0)
        tryCompare(s.menu, "visible", false, 2000)
        mouseClick(s.other)
        compare(s.otherClicks, 1)
    }

    function test_menuKeepsOpenAndDisabled() {
        const s = createTemporaryObject(scene, tc)
        mouseClick(s.button)
        settle(s.menu)
        mouseClick(find(s.menu, "menuItem2"))        // keepsOpen
        compare(s.chosen, ["Show hidden"])
        verify(s.menu.presented)
        mouseClick(find(s.menu, "menuItem4"))
        compare(s.chosen, ["Show hidden", "Delete all"])
        verify(!s.menu.presented)
    }

    function test_submenuOpensAndBack() {
        const s = createTemporaryObject(scene, tc)
        mouseClick(s.button)
        settle(s.menu)
        mouseClick(find(s.menu, "menuItem3"))
        verify(s.menu.submenuOpen)
        verify(s.menu.presented)
        const sub = find(s.menu, "submenu")
        verify(sub.visible)
        tryCompare(s.menu.panel, "opacity", 0.6, 2000)
        compare(s.chosen.length, 0)
        mouseClick(find(s.menu, "submenuBack"))
        verify(!s.menu.submenuOpen)
        tryCompare(s.menu.panel, "opacity", 1, 2000)
        mouseClick(find(s.menu, "menuItem3"))
        wait(100)
        mouseClick(find(s.menu, "submenuItem1"))
        compare(s.chosen, ["Kind"])
        verify(!s.menu.presented)
    }

    Component {
        id: popUpScene
        Item {
            width: 393
            height: 807
            property alias button: pb
            PopUpButton { id: pb; x: 200; y: 300; options: ["Never", "Daily", "Weekly", "Monthly"]; currentIndex: 1 }
        }
    }
    function test_popUpButtonShowsChoice() {
        const s = createTemporaryObject(popUpScene, tc)
        const pb = s.button
        compare(pb.text, "Daily")
        verify(find(pb, "buttonUpDown").visible)
        let activated = -1
        pb.activated.connect((i) => activated = i)
        const w0 = pb.width
        mouseClick(pb)
        const menu = pb.popUpMenu
        verify(menu.presented)
        settle(menu)
        verify(menu.panel.rowItem(1).item.checked)
        verify(!menu.panel.rowItem(3).item.checked)
        mouseClick(menu.panel.rowItem(3))
        compare(activated, 3)
        compare(pb.currentIndex, 3)
        compare(pb.text, "Monthly")
        verify(!menu.presented)
        tryVerify(() => Math.abs(pb.width - pb.implicitWidth) < 0.5 && pb.width > w0, 2000)
        tryCompare(menu, "visible", false, 2000)
        mouseClick(pb)
        settle(menu)
        verify(menu.panel.rowItem(3).item.checked)
        verify(!menu.panel.rowItem(1).item.checked)
        menu.close()
    }

    Component {
        id: navScene
        Item {
            width: 393
            height: 807
            property alias button: nb
            property alias menu: nm
            property int clicks: 0
            NavButton { id: nb; x: 330; y: 40; iconName: "plus"; menu: nm; onClicked: parent.clicks++ }
            Menu { id: nm; anchors.fill: parent; items: [{ text: "New note" }, { text: "New folder" }] }
        }
    }
    function test_navButtonMenu() {
        const s = createTemporaryObject(navScene, tc)
        let chosen = ""
        s.menu.triggered.connect((item) => chosen = item.text)
        mouseClick(s.button)
        verify(s.menu.presented)
        compare(s.clicks, 0)
        settle(s.menu)
        const c = sceneRect(s.menu.card), b = sceneRect(s.button)
        fuzzyCompare(c.x + c.width, b.x + b.width, 1)
        mouseClick(find(s.menu, "menuItem1"))
        compare(chosen, "New folder")
        // hold 0.3 s then slide onto a row and lift
        tryCompare(s.menu, "visible", false, 2000)
        const x = b.x + b.width / 2
        mousePress(tc, x, b.y + b.height / 2)
        tryVerify(() => s.menu.presented, 1000)
        settle(s.menu)
        const r0 = sceneRect(find(s.menu, "menuItem0"))
        mouseMove(tc, x - 20, r0.y + r0.height / 2, 20)
        mouseRelease(tc, x - 20, r0.y + r0.height / 2)
        compare(chosen, "New note")
        compare(s.clicks, 0)
    }

    function test_menuReducedMotionFades() {
        KitSettings.reduceMotionOverride = 1
        const s = createTemporaryObject(scene, tc)
        mouseClick(s.button)
        verify(s.menu.presented)
        wait(50)
        // no zoom: the card stays at full scale and only its opacity changes
        compare(s.menu.card.transform[0].xScale, 1)
        tryCompare(s.menu.card, "opacity", 1, 1000)
    }
}
