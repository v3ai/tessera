import QtQuick
import QtQuick
import QtCore
import QtTest
import Tessera.Kit
import TesseraApp.Calculator

// UI behaviour: tap keys, swipe the display, open the scientific panel and the history sheet.
TestCase {
    id: tc
    name: "Calculator"
    width: 393
    height: 807
    visible: true
    when: windowShown

    Component {
        id: viewComp
        CalculatorView {
            width: 393
            height: 807
            historyFile: tc.tmpHistory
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

    property string tmpHistory: StandardPaths.writableLocation(StandardPaths.TempLocation) + "/tessera-calc-test-history.ini"

    function init() { clearFile() }
    function clearFile() {
        const s = Qt.createQmlObject('import QtCore; Settings { location: "file://' + tmpHistory.toString().replace(/^file:\/\//, "") + '" }', tc)
        s.setValue("history", "[]")
        s.sync()
        s.destroy()
    }

    function makeView() {
        const v = createTemporaryObject(viewComp, tc)
        verify(v)
        wait(200)               // first polish pass
        return v
    }
    function tap(v, name) {
        const k = findChild(v, name)
        verify(k, name)
        mouseClick(k)
    }
    function tapKeys(v, names) {
        for (const n of names)
            tap(v, "key_" + n)
    }
    function shown(v) { return findChild(v, "display").text }

    function test_keysCalculate() {
        const v = makeView()
        compare(shown(v), "0")
        tapKeys(v, ["1", "2", "add", "3", "equals"])
        compare(shown(v), "15")
        compare(v.engine.history.length, 1)
    }

    function test_decimalsAreExact() {
        const v = makeView()
        tapKeys(v, ["0", "dot", "1", "add", "0", "dot", "2", "equals"])
        compare(shown(v), "0.3")
    }

    function test_precedence() {
        const v = makeView()
        tapKeys(v, ["2", "add", "3", "mul", "4", "equals"])
        compare(shown(v), "14")
    }

    function test_clearTogglesLabel() {
        const v = makeView()
        const clear = findChild(v, "key_clear")
        compare(clear.label, "AC")
        tapKeys(v, ["7"])
        compare(clear.label, "C")
        tapKeys(v, ["clear"])
        compare(shown(v), "0")
        compare(clear.label, "AC")
    }

    function test_pendingOperatorIsSelected() {
        const v = makeView()
        tapKeys(v, ["5", "add"])
        verify(findChild(v, "key_add").selected)
        verify(!findChild(v, "key_mul").selected)
        tapKeys(v, ["mul"])
        verify(findChild(v, "key_mul").selected)
        verify(!findChild(v, "key_add").selected)
        tapKeys(v, ["2"])
        verify(!findChild(v, "key_mul").selected)
    }

    function test_errorOnDivideByZero() {
        const v = makeView()
        tapKeys(v, ["1", "div", "0", "equals"])
        compare(shown(v), "Error")
        tapKeys(v, ["clear"])
        compare(shown(v), "0")
    }

    function test_longNumberShrinksAndGroups() {
        const v = makeView()
        const d = findChild(v, "display")
        const before = d.fontInfo.pixelSize
        for (let i = 0; i < 12; ++i)
            tapKeys(v, ["8"])
        compare(shown(v), "888,888,888,888")
        verify(d.fontInfo.pixelSize < before)
        verify(d.contentWidth <= d.width + 1)
    }

    function test_swipeDeletesLastDigit() {
        const v = makeView()
        tapKeys(v, ["1", "2", "3"])
        const touch = findChild(v, "displayTouch")
        mousePress(touch, 250, 100)
        mouseMove(touch, 220, 100, 100)
        mouseMove(touch, 200, 100, 100)
        mouseRelease(touch, 200, 100)
        compare(shown(v), "12")
        // swiping the other way works too, and one long swipe deletes several digits
        mousePress(touch, 100, 100)
        mouseMove(touch, 140, 100, 100)
        mouseMove(touch, 180, 100, 100)
        mouseRelease(touch, 180, 100)
        compare(shown(v), "0")
    }

    function test_swipeIgnoredForResults() {
        const v = makeView()
        tapKeys(v, ["4", "add", "5", "equals"])
        const touch = findChild(v, "displayTouch")
        mousePress(touch, 250, 100)
        mouseMove(touch, 200, 100, 100)
        mouseRelease(touch, 200, 100)
        compare(shown(v), "9")
    }

    function test_scientificPanel() {
        const v = makeView()
        const panel = findChild(v, "sciPanel")
        verify(!panel.visible)
        mouseClick(findChild(v, "sciToggle"))
        tryCompare(panel, "visible", true, 2000)
        tryVerify(function () { return panel.height > panel.parent.height * 0.2 - 1 }, 2000)
        tryVerify(function () { return findChild(v, "sci_sqrt").height === 44 })
        wait(600)
        tapKeys(v, ["8", "1"])
        mouseClick(findChild(v, "sci_sqrt"))
        compare(shown(v), "9")
        mouseClick(findChild(v, "sci_sq"))
        compare(shown(v), "81")
        // the keypad stays usable while the panel is open
        tapKeys(v, ["add", "1", "equals"])
        compare(shown(v), "82")
        mouseClick(findChild(v, "sciToggle"))
        tryCompare(panel, "visible", false, 3000)
    }

    function test_degreesAndRadians() {
        const v = makeView()
        mouseClick(findChild(v, "sciToggle"))
        wait(600)
        tapKeys(v, ["9", "0"])
        mouseClick(findChild(v, "sci_sin"))
        compare(shown(v), "1")
        compare(findChild(v, "angleMode").text, "Deg")
        mouseClick(findChild(v, "sci_angle"))
        compare(findChild(v, "angleMode").text, "Rad")
        tapKeys(v, ["clear", "clear", "0"])
        mouseClick(findChild(v, "sci_cos"))
        compare(shown(v), "1")
    }

    function test_secondFunctions() {
        const v = makeView()
        mouseClick(findChild(v, "sciToggle"))
        wait(600)
        tapKeys(v, ["1"])
        mouseClick(findChild(v, "sci_second"))
        mouseClick(findChild(v, "sci_atan"))
        compare(shown(v), "45")
    }

    function test_parenthesesFromKeys() {
        const v = makeView()
        mouseClick(findChild(v, "sciToggle"))
        wait(600)
        mouseClick(findChild(v, "sci_("))
        tapKeys(v, ["2", "add", "3"])
        mouseClick(findChild(v, "sci_)"))
        tapKeys(v, ["mul", "4", "equals"])
        compare(shown(v), "20")
    }

    function test_historySheet() {
        const v = makeView()
        tapKeys(v, ["2", "add", "3", "equals", "mul", "4", "equals"])
        compare(shown(v), "20")
        const sheet = findChild(v, "historySheet")
        verify(!sheet.presented)
        mouseClick(findChild(v, "historyButton"))
        tryCompare(sheet, "presented", true, 1000)
        wait(700)
        const list = findChild(v, "historyList")
        verify(list)
        tryCompare(list, "count", 2, 1000)
        // the sheet is not inside an AppWindow here, so rows are laid out in the view itself
        const row = findChild(list, "historyRow1")
        verify(row)
        compare(row.title, "5")
        compare(row.subtitle, "2 + 3")
        mouseClick(row)
        tryCompare(sheet, "presented", false, 2000)
        compare(shown(v), "5")
    }

    function test_historyClearAndEmptyState() {
        const v = makeView()
        mouseClick(findChild(v, "historyButton"))
        wait(700)
        const empty = findChild(v, "historyEmpty")
        verify(empty.visible)
        tapKeys(v, ["1", "add", "1", "equals"])
        verify(!empty.visible)
        v.engine.clearHistory()
        verify(empty.visible)
    }

    function test_pasteAndCopyValue() {
        const v = makeView()
        tapKeys(v, ["1", "2", "dot", "5"])
        v.copyValue()
        compare(findChild(v, "toast").shown, true)
        verify(v.engine.setText("1,000.25"))
        compare(shown(v), "1,000.25")
        tapKeys(v, ["add", "1", "equals"])
        compare(shown(v), "1,001.25")
    }

    function test_longPressOpensMenu() {
        const v = makeView()
        const menu = findChild(v, "displayMenu")
        const touch = findChild(v, "displayTouch")
        mousePress(touch, 200, 100)
        wait(900)
        mouseRelease(touch, 200, 100)
        tryCompare(menu, "presented", true, 1000)
        menu.dismiss()
    }

    function test_dragOffKeyEntersNothing() {
        const v = makeView()
        const k = findChild(v, "key_7")
        mousePress(k, k.width / 2, k.height / 2)
        mouseMove(k, k.width / 2, k.height * 3, 50)
        mouseRelease(k, k.width / 2, k.height * 3)
        compare(shown(v), "0")
        mouseClick(k)
        compare(shown(v), "7")
    }

    function test_touchTargetsAtLeast44() {
        const v = makeView()
        mouseClick(findChild(v, "sciToggle"))
        tryVerify(function () { return findChild(v, "sci_sqrt").height >= 44 })
        verify(findChild(v, "key_7").height >= 44)
        verify(findChild(v, "historyButton").height >= 44)
    }

    function test_historyPersists() {
        const v = makeView()
        tapKeys(v, ["6", "mul", "7", "equals"])
        compare(v.engine.history.length, 1)
        v.destroy()
        wait(50)
        const v2 = makeView()
        compare(v2.engine.history.length, 1)
        compare(v2.engine.history[0].result, "42")
        v2.engine.clearHistory()
        const v3 = makeView()
        compare(v3.engine.history.length, 0)
    }
}
