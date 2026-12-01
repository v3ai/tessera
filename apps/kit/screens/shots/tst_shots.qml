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
                    KitWheelPicker {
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
                    KitWheelPicker {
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
    Component {
        id: menuScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            property alias row: holdRow
            property alias menu: cm
            Item {
                id: content
                anchors.fill: parent
                Column {
                    y: 40
                    width: parent.width
                    spacing: 16
                    KitText { x: 16; text: "Notes"; font: KitTheme.largeTitle }
                    Rectangle {
                        x: 16; width: parent.width - 32; height: 3 * 60; radius: 12
                        color: KitTheme.groupedRowBackground
                        clip: true
                        Column {
                            width: parent.width
                            ListRow { title: "Groceries"; subtitle: "Milk, eggs, bread" }
                            ListRow {
                                id: holdRow
                                title: "Trip ideas"
                                subtitle: "Coast road, two nights"
                                contextMenu: cm
                            }
                            ListRow { title: "Reading list"; subtitle: "Four books"; isLast: true }
                        }
                    }
                }
            }
            ContextMenu {
                id: cm
                anchors.fill: parent
                backdropSource: content
                items: [{ text: "Favourite", icon: "star" },
                        { inline: true, children: [{ text: "Share copy", icon: "share" }, { text: "Move to folder", icon: "folder" }] },
                        { text: "Delete", icon: "trash", destructive: true }]
            }
        }
    }
    function test_context_menu_preview() {
        const s = createTemporaryObject(menuScene, tc)
        wait(200)
        mousePress(s.row, 120, 30)
        wait(1300)
        save(s, "context-menu-preview")
        mouseRelease(s.row, 120, 30)
        s.menu.dismiss()
        wait(500)
    }
    Component {
        id: buttonsScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            Column {
                y: 40
                x: 16
                width: parent.width - 32
                spacing: 18
                KitText { text: "Buttons"; font: KitTheme.largeTitle }
                Repeater {
                    model: ["filled", "tinted", "gray", "plain"]
                    delegate: Row {
                        required property string modelData
                        spacing: 10
                        KitButton { anchors.verticalCenter: parent.verticalCenter; text: "Large"; style: modelData; size: "large" }
                        KitButton { anchors.verticalCenter: parent.verticalCenter; text: "Medium"; style: modelData; size: "medium"; iconName: "plus" }
                        KitButton { anchors.verticalCenter: parent.verticalCenter; text: "Small"; style: modelData; size: "small" }
                        KitButton { anchors.verticalCenter: parent.verticalCenter; text: "Mini"; style: modelData; size: "mini" }
                    }
                }
                Row {
                    spacing: 10
                    KitButton { text: "Delete"; style: "filled"; role: "destructive"; size: "medium" }
                    KitButton { text: "Saving"; style: "filled"; busy: true; busyText: "Saving"; size: "medium" }
                    KitButton { text: "Rounded"; style: "tinted"; cornerStyle: "rounded"; size: "medium" }
                }
                Rectangle {
                    width: parent.width
                    height: 120
                    radius: 16
                    gradient: Gradient {
                        GradientStop { position: 0; color: KitTheme.teal }
                        GradientStop { position: 1; color: KitTheme.indigo }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: 12
                        KitButton { text: "Glass"; style: "glass"; iconName: "camera"; size: "medium" }
                        KitButton { text: "Capture"; style: "prominentGlass"; size: "medium" }
                    }
                }
            }
        }
    }
    Component {
        id: progressScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            Column {
                y: 40
                x: 16
                width: parent.width - 32
                spacing: 24
                KitText { text: "Progress"; font: KitTheme.largeTitle }
                Row {
                    spacing: 28
                    Spinner { running: true; head: 2; anchors.verticalCenter: parent.verticalCenter }
                    Spinner { running: true; size: 37; head: 5; anchors.verticalCenter: parent.verticalCenter }
                    ProgressRing { size: 20; progress: 0.3; anchors.verticalCenter: parent.verticalCenter }
                    ProgressRing { size: 28; progress: 0.62; cancellable: true; anchors.verticalCenter: parent.verticalCenter }
                    ProgressRing { size: 44; progress: 0.85; anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle {
                    width: parent.width
                    height: 124
                    radius: 12
                    color: KitTheme.groupedRowBackground
                    Column {
                        x: 16
                        y: 16
                        width: parent.width - 32
                        spacing: 22
                        ProgressBar { width: parent.width; progress: 0.25; label: "Downloading maps"; valueText: "3 of 12" }
                        ProgressBar { width: parent.width; progress: 0.7 }
                        ProgressBar { width: parent.width; progress: 0.01; tint: KitTheme.green }
                    }
                }
            }
        }
    }
    function test_progress() {
        const s = createTemporaryObject(progressScene, tc)
        wait(100)
        save(s, "progress")
    }
    Component {
        id: menuButtonScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            property alias sort: sortButton
            property alias add: addButton
            property alias repeat: repeatButton
            KitText { x: 16; y: 40; text: "Files"; font: KitTheme.largeTitle }
            NavButton { id: addButton; x: 393 - 16 - width; y: 40; iconName: "plus"; menu: addMenu }
            KitButton { id: sortButton; x: 16; y: 110; text: "Sort"; iconName: "list"; style: "gray"; size: "small"; menu: sortMenu }
            Rectangle {
                x: 16; y: 560; width: parent.width - 32; height: 44; radius: 12
                color: KitTheme.groupedRowBackground
                KitText { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "Repeat"; font: KitTheme.body }
                PopUpButton {
                    id: repeatButton
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    options: ["Never", "Every day", "Every week", "Every month", "Every year"]
                    currentIndex: 2
                    tint: KitTheme.secondaryLabel
                }
            }
            Menu {
                id: sortMenu
                anchors.fill: parent
                items: [{ text: "Name", checked: true }, { text: "Date modified", checked: false },
                        { text: "Size", checked: false }, { text: "Kind", checked: false }]
            }
            Menu {
                id: addMenu
                anchors.fill: parent
                title: "New item"
                items: [{ inline: true, children: [{ text: "New note", icon: "pencil" }, { text: "New folder", icon: "folder" }] },
                        { inline: true, children: [{ text: "Scan document", subtitle: "Uses the camera", icon: "camera" },
                                                   { text: "Import", icon: "arrow-down", disabled: true }] },
                        { text: "More", children: [{ text: "From clipboard" }, { text: "From link" }] },
                        { text: "Delete all", icon: "trash", destructive: true }]
            }
        }
    }
    function test_menu_button() {
        const s = createTemporaryObject(menuButtonScene, tc)
        wait(100)
        mouseClick(s.sort)
        wait(600)
        save(s.Window.window.contentItem, "menu-button")
        s.sort.menu.close()
        wait(500)
    }
    function test_menu_sections() {
        const s = createTemporaryObject(menuButtonScene, tc)
        wait(100)
        mouseClick(s.add)
        wait(600)
        save(s.Window.window.contentItem, "menu-sections")
        s.add.menu.close()
        wait(500)
    }
    function test_menu_popup() {
        const s = createTemporaryObject(menuButtonScene, tc)
        wait(100)
        mouseClick(s.repeat)
        wait(600)
        save(s.Window.window.contentItem, "menu-popup")
        s.repeat.popUpMenu.close()
        wait(500)
    }
    Component {
        id: sliderScene
        Rectangle {
            width: 393
            height: 807
            color: KitTheme.groupedBackground
            Column {
                y: 40
                x: 16
                width: parent.width - 32
                spacing: 16
                KitText { text: "Sliders"; font: KitTheme.largeTitle }
                Rectangle {
                    width: parent.width
                    height: sliderCol.height + 40
                    radius: 12
                    color: KitTheme.groupedRowBackground
                    Column {
                        id: sliderCol
                        x: 16
                        y: 20
                        width: parent.width - 32
                        spacing: 30
                        Slider { width: parent.width; value: 0.4; minIcon: "minus"; maxIcon: "plus" }
                        Slider { width: parent.width; from: 0; to: 6; stepSize: 1; value: 2 }
                        Slider { width: parent.width; from: -1; to: 1; neutralValue: 0; value: 0.45; tint: KitTheme.orange }
                        Slider { width: parent.width; ticks: 5; value: 0.75; minIcon: "moon"; maxIcon: "sun" }
                    }
                }
            }
        }
    }
    function test_slider_ticks() {
        const s = createTemporaryObject(sliderScene, tc)
        wait(300)
        save(s, "slider-ticks")
    }
    function test_buttons() {
        const s = createTemporaryObject(buttonsScene, tc)
        wait(300)
        save(s, "buttons")
    }
    function test_buttons_dark() {
        KitSettings.darkOverride = 1
        const s = createTemporaryObject(buttonsScene, tc)
        wait(300)
        save(s, "buttons-dark")
        KitSettings.darkOverride = -1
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
