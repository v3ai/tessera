// Screenshot scenes for Kit components that have no gallery page yet (run by make-screens.sh,
// not part of the test suite). Each test_<name> builds a scene and saves apps/kit/screens/
// <name>.png at scale 2 (software renderer).
import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitShots"
    width: 393
    height: 807
    visible: true
    when: windowShown

    // Saves next to this directory: apps/kit/screens/<name>.png
    function save(item, name) {
        const path = Qt.resolvedUrl("../" + name + ".png").toString().replace(/^file:\/\//, "")
        let done = false
        item.grabToImage((r) => { r.saveToFile(path); done = true }, Qt.size(item.width * 2, item.height * 2))
        tryVerify(() => done, 5000)
        console.log("saved " + path)
    }

    Component {
        id: wheelsScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            Column {
                y: 40
                width: parent.width
                spacing: 20
                KitText { x: 16; text: "Wheels"; font: KitTheme.largeTitle }
                Rectangle {
                    x: 16; width: parent.width - 32; height: 216; radius: 12
                    color: KitTheme.groupedRowBackground
                    WheelPicker {
                        anchors.fill: parent
                        columns: [{ model: ["January", "February", "March", "April", "May", "June", "July",
                                            "August", "September", "October", "November", "December"],
                                    index: 3, wrap: true },
                                  { count: 31, labelAt: (i) => String(i + 1), wrap: true, index: 20 },
                                  { count: 200, labelAt: (i) => String(1950 + i), index: 75 }]
                    }
                }
                Rectangle {
                    x: 16; width: parent.width - 32; height: 216; radius: 12
                    color: KitTheme.groupedRowBackground
                    WheelPicker {
                        anchors.fill: parent
                        columns: [{ count: 24, labelAt: (i) => String(i), unit: "hours", alignment: "right", index: 1, width: 150 },
                                  { count: 60, labelAt: (i) => String(i), unit: "min", alignment: "right", index: 30, width: 150 }]
                    }
                }
            }
        }
    }
    Component {
        id: calendarScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            property alias compact: compactPicker
            property alias timeRow: timeRow
            Column {
                y: 40
                width: parent.width
                spacing: 16
                KitText { x: 16; text: "Dates"; font: KitTheme.largeTitle }
                Rectangle {
                    x: 16; width: parent.width - 32; height: cal.implicitHeight + 8; radius: 12
                    color: KitTheme.groupedRowBackground
                    DatePicker {
                        id: cal
                        y: 4
                        width: parent.width
                        mode: "dateAndTime"
                        style: "inline"
                        locale: Qt.locale("en_US")
                        today: new Date(2025, 3, 8)
                        date: new Date(2025, 3, 21, 9, 41)
                    }
                }
                Rectangle {
                    x: 16; width: parent.width - 32; height: 44; radius: 12
                    color: KitTheme.groupedRowBackground
                    KitText { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "Starts"; font: KitTheme.body }
                    DatePicker {
                        id: compactPicker
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        mode: "dateAndTime"
                        locale: Qt.locale("en_US")
                        today: new Date(2025, 3, 8)
                        date: new Date(2025, 3, 21, 9, 41)
                    }
                }
                Rectangle {
                    x: 16; width: parent.width - 32; height: timeRow.height; radius: 12; clip: true
                    color: KitTheme.groupedRowBackground
                    TimeRow { id: timeRow; width: parent.width; title: "Alarm"; locale: Qt.locale("en_US"); date: new Date(2025, 3, 21, 7, 30) }
                }
            }
        }
    }
    function test_pickers_calendar() {
        const s = createTemporaryObject(calendarScene, tc)
        wait(300)
        save(s, "pickers-calendar")
    }
    function test_pickers_compact() {
        const s = createTemporaryObject(calendarScene, tc)
        wait(200)
        mouseClick(findPill(s.compact, "datePill"))
        wait(700)
        save(s.Window.window.contentItem, "pickers-compact")
        s.compact.popover.close()
        wait(400)
    }
    function test_pickers_time_inline() {
        const s = createTemporaryObject(calendarScene, tc)
        wait(200)
        mouseClick(findPill(s.timeRow, "timePill"))
        wait(800)
        save(s, "pickers-time-inline")
    }
    function findPill(item, name) {
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findPill(item.children[i], name)
            if (r)
                return r
        }
        return null
    }
    function test_pickers_wheels() {
        const s = createTemporaryObject(wheelsScene, tc)
        wait(300)
        save(s, "pickers-wheels")
    }
    function test_pickers_wheels_dark() {
        KitSettings.darkOverride = 1
        const s = createTemporaryObject(wheelsScene, tc)
        wait(300)
        save(s, "pickers-wheels-dark")
        KitSettings.darkOverride = -1
    }
}
