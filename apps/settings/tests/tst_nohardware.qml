// TESSERA_FAKE_CAPS: accelerometer=0,camera=0,modem=0
import QtQuick
import QtTest
import Tessera.Kit
import TesseraApp.Settings

// Settings on a phone without a motion sensor (and no camera, no modem): rows that need the hardware
// say so instead of offering a switch that does nothing; the Device page lists what is missing.
TestCase {
    id: tc
    name: "SettingsNoHardware"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: stackComp
        NavigationStack {
            width: 393
            height: 807
            initialItem: Component { RootPage { } }
        }
    }

    function findChild(item, name) {
        if (!item)
            return null
        if (item.objectName === name)
            return item
        for (let i = 0; i < item.children.length; ++i) {
            const r = findChild(item.children[i], name)
            if (r)
                return r
        }
        return null
    }

    property var nav: null

    function start() {
        nav = createTemporaryObject(stackComp, tc)
        verify(nav)
        wait(250)
        return nav
    }
    function open(panel) {
        verify(findChild(nav, "rootPage").open(panel))
        tryCompare(nav, "progress", 1, 3000)
        wait(150)
        return nav.currentPage
    }

    function test_parallaxIsOffAndDisabledWithoutAnAccelerometer() {
        compare(KitDevice.hasAccelerometer, false)
        PrefsStore.remove("display.parallax")
        start()
        const p = open("display")
        const row = findChild(p, "parallaxRow")
        compare(row.enabled, false)
        compare(findChild(row, "rowSwitch").checked, false, "never shown on without a sensor")
    }

    function test_deviceReportNamesTheMissingHardware() {
        const report = KitDevice.report()
        verify(report.indexOf("Missing: camera, modem, accelerometer") >= 0, report)
        verify(report.indexOf("Has: vibration motor, ambient light sensor, proximity sensor") >= 0, report)
        compare(KitDevice.missingCapabilities.length, 3)
    }

    function test_devicePageShowsNotFound() {
        start()
        const g = open("general")
        mouseClick(findChild(g, "row-about"))
        tryCompare(nav, "depth", 3, 3000)
        tryCompare(nav, "progress", 1, 3000)
        mouseClick(findChild(nav.currentPage, "deviceRow"))
        tryCompare(nav, "depth", 4, 3000)
        tryCompare(nav, "progress", 1, 3000)
        const d = nav.currentPage
        compare(findChild(findChild(d, "cap-accelerometer"), "rowValue").text, "Not found")
        compare(findChild(findChild(d, "cap-camera"), "rowValue").text, "Not found")
        compare(findChild(findChild(d, "cap-haptics"), "rowValue").text, "Present")
    }
}
