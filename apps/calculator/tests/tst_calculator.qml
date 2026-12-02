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

    // A file of this run alone: a fixed name in /tmp collides with other users and parallel runs.
    property string tmpHistory: StandardPaths.writableLocation(StandardPaths.TempLocation) + "/tessera-calc-test-history-" + Date.now().toString(36) + Math.random().toString(36).slice(2, 8) + ".ini"

    function init() { clearFile() }
    function clearFile() {
        const s = Qt.createQmlObject('import QtCore; Settings { location: "file://' + tmpHistory.toString().replace(/^file:\/\//, "") + '" }', tc)
        s.setValue("history", "[]")
        s.setValue("scientific", false)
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
    // Basic / Scientific through the mode key's menu.
    function setMode(v, scientific) {
        mouseClick(findChild(v, "key_mode"))
        const menu = findChild(v, "modeMenu")
        tryCompare(menu, "presented", true, 1000)
        menu.triggered(scientific ? 1 : 0)
        menu.dismiss()
        compare(v.sciOpen, scientific)
        wait(600)
    }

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

    function test_deleteKeyRemovesDigit() {
        const v = makeView()
        const clear = findChild(v, "key_clear")
        compare(clear.label, "AC")
        compare(clear.glyph, "")
        tapKeys(v, ["7", "8"])
        // a delete-left glyph while a number is being typed
        compare(clear.label, "Delete")
        verify(clear.glyph !== "")
        compare(clear.Accessible.name, "delete")
        tapKeys(v, ["clear"])
        compare(shown(v), "7")
        tapKeys(v, ["clear"])
        compare(shown(v), "0")
        compare(clear.label, "AC")
        // after an operator the key is AC and clears everything
        tapKeys(v, ["4", "add"])
        compare(clear.label, "AC")
        tapKeys(v, ["clear"])
        compare(v.engine.expression, "")
        compare(shown(v), "0")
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
        // swiping the other way works too
        mousePress(touch, 100, 100)
        mouseMove(touch, 140, 100, 100)
        mouseRelease(touch, 140, 100)
        compare(shown(v), "1")
    }

    function test_oneDigitPerSwipe() {
        const v = makeView()
        tapKeys(v, ["1", "2", "3", "4"])
        const touch = findChild(v, "displayTouch")
        // one long drag of 150 pt deletes exactly one digit
        mousePress(touch, 300, 100)
        for (let x = 280; x >= 150; x -= 20)
            mouseMove(touch, x, 100, 30)
        mouseRelease(touch, 150, 100)
        compare(shown(v), "123")
        // a mostly vertical drag deletes nothing
        mousePress(touch, 200, 60)
        mouseMove(touch, 215, 90, 50)
        mouseMove(touch, 230, 120, 50)
        mouseRelease(touch, 230, 120)
        compare(shown(v), "123")
        // the number nudges at most 8 pt and springs back
        mousePress(touch, 300, 100)
        mouseMove(touch, 250, 100, 50)
        mouseMove(touch, 150, 100, 50)
        const tr = findChild(v, "display").parent.transform[0]
        verify(Math.abs(tr.x) <= 8.01)
        mouseRelease(touch, 150, 100)
        tryVerify(() => Math.abs(tr.x) < 0.5, 2000)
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
        setMode(v, true)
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
        setMode(v, false)
        tryCompare(panel, "visible", false, 3000)
    }

    function test_degreesAndRadians() {
        const v = makeView()
        setMode(v, true)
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
        setMode(v, true)
        wait(600)
        tapKeys(v, ["1"])
        mouseClick(findChild(v, "sci_second"))
        mouseClick(findChild(v, "sci_atan"))
        compare(shown(v), "45")
    }

    function test_parenthesesFromKeys() {
        const v = makeView()
        setMode(v, true)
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

    function test_longPressShowsCopyCallout() {
        const v = makeView()
        tapKeys(v, ["4", "2"])
        const callout = findChild(v, "editCallout")
        verify(!callout.shown)
        const touch = findChild(v, "displayTouch")
        mousePress(touch, 200, 100)
        wait(900)
        mouseRelease(touch, 200, 100)
        tryCompare(callout, "shown", true, 1000)
        wait(100)
        mouseClick(findChild(callout, "calloutCopy"))
        verify(!callout.shown)
        compare(findChild(v, "toast").shown, true)
        // with a number on the clipboard the callout offers Paste too
        tapKeys(v, ["clear", "clear"])
        mousePress(touch, 200, 100)
        wait(900)
        mouseRelease(touch, 200, 100)
        tryCompare(callout, "shown", true, 1000)
        verify(callout.canPaste)
        wait(100)
        mouseClick(findChild(callout, "calloutPaste"))
        compare(shown(v), "42")
    }

    function test_keyCancelsWhenDraggedOff() {
        const v = makeView()
        const k = findChild(v, "key_7")
        // 40 pt below the key is outside the 12 pt tolerance: cancelled, highlight gone
        mousePress(k, k.width / 2, k.height / 2)
        verify(k.pressed)
        mouseMove(k, k.width / 2, k.height + 40, 50)
        verify(!k.pressed)
        mouseRelease(k, k.width / 2, k.height + 40)
        compare(shown(v), "0")
        // 8 pt off the edge is still inside the tolerance: it counts
        mousePress(k, k.width / 2, k.height / 2)
        mouseMove(k, k.width + 8, k.height / 2, 50)
        verify(k.pressed)
        mouseRelease(k, k.width + 8, k.height / 2)
        compare(shown(v), "7")
        // sliding off and back on restores it
        mousePress(k, k.width / 2, k.height / 2)
        mouseMove(k, k.width / 2, -60, 50)
        verify(!k.pressed)
        mouseMove(k, k.width / 2, k.height / 2, 50)
        verify(k.pressed)
        mouseRelease(k, k.width / 2, k.height / 2)
        compare(shown(v), "77")
    }

    function test_keyHighlightImmediate() {
        const v = makeView()
        const k = findChild(v, "key_8")
        const hl = findChild(k, "keyHighlight")
        compare(hl.opacity, 0)
        mousePress(k, k.width / 2, k.height / 2)
        compare(hl.opacity, 1)                       // no ramp on touch down
        mouseRelease(k, k.width / 2, k.height / 2)
        wait(80)
        verify(hl.opacity > 0 && hl.opacity < 1)     // fading out ...
        tryCompare(hl, "opacity", 0, 1000)           // ... over about 300 ms
        compare(shown(v), "8")
    }

    function test_operatorColours() {
        const v = makeView()
        const add = findChild(v, "key_add")
        compare(add.fillColor, KitTheme.orange)
        tapKeys(v, ["3", "add"])
        verify(add.selected)
        compare(add.textColor, KitTheme.orange)      // selected: white fill, orange glyph
        compare(findChild(v, "key_equals").fillColor, KitTheme.orange)
    }

    function test_keyLayoutSingleZeroAndModeKey() {
        const v = makeView()
        const zero = findChild(v, "key_0")
        const mode = findChild(v, "key_mode")
        const seven = findChild(v, "key_7")
        compare(zero.width, seven.width)            // a single circle
        compare(mode.x, seven.x)                    // bottom-left
        compare(zero.x, findChild(v, "key_8").x)
        compare(mode.y, zero.y)
        verify(findChild(v, "historyButton").x < 40)  // history at the top-left
    }

    function test_modeMenuOpensScientific() {
        const v = makeView()
        const panel = findChild(v, "sciPanel")
        verify(!panel.visible)
        setMode(v, true)
        tryCompare(panel, "visible", true, 2000)
        verify(findChild(v, "angleMode").visible)
        // remembered across restarts
        v.destroy()
        wait(50)
        const v2 = makeView()
        verify(v2.sciOpen)
        setMode(v2, false)
        tryCompare(findChild(v2, "sciPanel"), "visible", false, 3000)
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
        setMode(v, true)
        tryVerify(function () { return findChild(v, "sci_sqrt").height >= 44 })
        verify(findChild(v, "key_7").height >= 44)
        verify(findChild(v, "historyButton").height >= 44)
        verify(findChild(v, "historyButton").width >= 44)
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
