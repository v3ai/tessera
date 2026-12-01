import QtQuick
import QtTest
import Tessera.Kit

TestCase {
    id: tc
    name: "KitTextFields"
    width: 393
    height: 807
    visible: true
    when: windowShown

    function init() {
        KitSettings.darkOverride = -1
        KitHaptics.reset()
        KitClipboard.clear()
    }
    function cleanup() {
        KitClipboard.clear()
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
    // Point of text position `pos` in `field` coordinates (middle of the line).
    function posPoint(field, pos) {
        const r = field.editor.positionToRectangle(pos)
        return field.editor.mapToItem(field, r.x, r.y + r.height / 2)
    }
    function tap(field, pos) {
        const p = posPoint(field, pos)
        mouseClick(field, p.x, p.y)
    }
    function doubleTap(field, pos) {
        const p = posPoint(field, pos)
        mouseClick(field, p.x, p.y)
        wait(60)
        mouseClick(field, p.x, p.y)
    }
    function settle() { wait(400) }   // past the double-tap window

    Component {
        id: fieldComp
        KitTextField { x: 16; y: 200; width: 361; style: "rounded" }
    }
    Component {
        id: areaComp
        KitTextArea { x: 16; y: 200; width: 361; height: 120 }
    }

    // ------------------------------------------------------------------ K8 fields
    function test_contentTypeHints() {
        const f = createTemporaryObject(fieldComp, tc, { contentType: "email" })
        verify(f.inputMethodHints & Qt.ImhEmailCharactersOnly)
        verify(f.inputMethodHints & Qt.ImhNoAutoUppercase)
        f.contentType = "name"
        verify(f.inputMethodHints & Qt.ImhPreferUppercase)
        f.contentType = "digits"
        verify(f.inputMethodHints & Qt.ImhDigitsOnly)
        f.contentType = "phone"
        verify(f.inputMethodHints & Qt.ImhDialableCharactersOnly)
        f.contentType = "password"
        verify(f.secure)
        verify(f.inputMethodHints & Qt.ImhHiddenText)
        verify(f.inputMethodHints & Qt.ImhSensitiveData)
        compare(f.editor.echoMode, TextInput.Password)
        f.contentType = "search"
        compare(f.enterKeyType, Qt.EnterKeySearch)
        verify(f.returnKeyAutoEnable)
        f.contentType = "text"
        compare(f.enterKeyType, Qt.EnterKeyDefault)
        f.returnKey = "next"
        compare(f.enterKeyType, Qt.EnterKeyNext)
        f.returnKey = "send"
        compare(f.enterKeyType, Qt.EnterKeySend)
        f.autocorrection = false
        verify(f.inputMethodHints & Qt.ImhNoPredictiveText)
        const a = createTemporaryObject(areaComp, tc)
        verify(a.inputMethodHints & Qt.ImhMultiLine)
    }

    function test_placeholderHiddenByTextNotFocus() {
        const f = createTemporaryObject(fieldComp, tc, { placeholder: "Name" })
        const ph = find(f, "placeholder")
        verify(ph.visible)
        f.forceActiveFocus()
        verify(ph.visible, "placeholder stays while focused and empty")
        keyClick(Qt.Key_A)
        verify(!ph.visible)
    }

    function test_clearButtonClearsAndKeepsFocus() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello" })
        const clear = find(f, "clearButton")
        verify(!clear.visible, "whileEditing: hidden until focused")
        f.forceActiveFocus()
        verify(clear.visible)
        mouseClick(clear)
        compare(f.text, "")
        verify(f.editing, "focus kept")
        verify(!clear.visible)
        f.clearButton = "always"
        f.text = "x"
        f.editor.focus = false
        verify(clear.visible)
        f.clearButton = "never"
        verify(!clear.visible)
    }

    function test_caretSolidWhileTypingThenBlinks() {
        const f = createTemporaryObject(fieldComp, tc)
        const caret = find(f, "caret")
        verify(!caret.visible)
        f.forceActiveFocus()
        verify(caret.visible)
        compare(caret.width, 2)
        compare(caret.color, KitTheme.accent)
        keyClick(Qt.Key_H)
        keyClick(Qt.Key_I)
        verify(!f.interaction.caretBlinking)
        compare(caret.opacity, 1)
        tryVerify(() => f.interaction.caretBlinking, 1000)
        tryVerify(() => caret.opacity < 0.5, 1500, "caret blinks")
        keyClick(Qt.Key_J)
        verify(!f.interaction.caretBlinking)
        compare(caret.opacity, 1)
    }

    function test_selectionKeepsTextColour() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello" })
        compare(f.editor.selectedTextColor, f.editor.color)
        verify(Math.abs(f.editor.selectionColor.a - 0.25) < 0.01)
        KitSettings.darkOverride = 1
        compare(f.editor.selectedTextColor, f.editor.color)
        verify(Math.abs(f.editor.selectionColor.a - 0.35) < 0.01)
        KitSettings.darkOverride = -1
        const a = createTemporaryObject(areaComp, tc)
        compare(a.editor.selectedTextColor, a.editor.color)
    }

    function test_returnAutoEnableAndNext() {
        const col = createTemporaryObject(nextComp, tc)
        const first = col.children[0], second = col.children[1]
        first.forceActiveFocus()
        keyClick(Qt.Key_Return)
        verify(second.editing, "next moves focus to the following field")
        const s = createTemporaryObject(fieldComp, tc, { contentType: "search" })
        const spy = createTemporaryObject(spyComp, tc, { target: s, signalName: "accepted" })
        s.forceActiveFocus()
        keyClick(Qt.Key_Return)
        compare(spy.count, 0, "auto-enable: nothing to search")
        keyClick(Qt.Key_A)
        keyClick(Qt.Key_Return)
        compare(spy.count, 1)
    }
    Component { id: spyComp; SignalSpy { } }
    Component {
        id: nextComp
        Column {
            y: 100
            width: 393
            KitTextField { width: 393; returnKey: "next" }
            KitTextField { width: 393 }
        }
    }

    // ------------------------------------------------------------------ K9 gestures
    function test_tapFocusesWithCaretAtEnd() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        tap(f, 2)
        verify(f.editing)
        compare(f.cursorPosition, 11, "single line: caret at the end")
        settle()
        tap(f, 2)
        compare(f.cursorPosition, 0, "focused: nearest word boundary")
        settle()
        tap(f, 4)
        compare(f.cursorPosition, 5)
    }

    function test_doubleTapSelectsWordWithHandles() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        doubleTap(f, 8)
        compare(f.selectionStart, 6)
        compare(f.selectionEnd, 11)
        verify(f.interaction.handlesVisible)
        verify(find(f, "selectionStartHandle").visible)
        verify(find(f, "selectionEndHandle").visible)
        tryVerify(() => f.interaction.menu.shown)
        compare(f.interaction.caretVisible, false, "no caret over a selection")
    }

    function test_tripleTapSelectsParagraph() {
        const a = createTemporaryObject(areaComp, tc, { text: "one two\nthree four" })
        const p = a.editor.positionToRectangle(10)
        const q = a.editor.mapToItem(a, p.x, p.y + p.height / 2)
        mouseClick(a, q.x, q.y); wait(50)
        mouseClick(a, q.x, q.y); wait(50)
        mouseClick(a, q.x, q.y)
        compare(a.selectionStart, 8)
        compare(a.selectionEnd, 18)
    }

    function test_dragEndHandleNeverCrosses() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        doubleTap(f, 8)
        compare(f.selectedText, "world")
        settle()
        const end = posPoint(f, 11)
        const start = posPoint(f, 6)
        mousePress(f, end.x, end.y)
        for (let i = 1; i <= 10; ++i)
            mouseMove(f, end.x - (end.x - start.x + 60) * i / 10, end.y)
        verify(f.interaction.loupe.shown, "loupe at the dragged end")
        verify(!f.interaction.menu.shown, "menu hidden during the drag")
        mouseRelease(f, start.x - 60, end.y)
        verify(f.selectionEnd - f.selectionStart >= 1)
        compare(f.selectionStart, 6)
        tryVerify(() => !f.interaction.loupe.shown)
        tryVerify(() => f.interaction.menu.shown, 1000, "menu back on release")
    }

    function test_dragStartHandleKeepsOffset() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello brave world" })
        doubleTap(f, 8)
        compare(f.selectedText, "brave")
        settle()
        const s = posPoint(f, 6)
        // Grab 3 pt right of the start handle: no jump on press.
        mousePress(f, s.x + 3, s.y)
        mouseMove(f, s.x + 3, s.y + 3)
        mouseMove(f, s.x + 3, s.y + 6)
        compare(f.interaction.dragMode, "start")
        compare(f.selectionStart, 6)
        const w = posPoint(f, 0)
        mouseMove(f, w.x + 3, s.y)
        mouseRelease(f, w.x + 3, s.y)
        compare(f.selectionStart, 0)
        compare(f.selectionEnd, 11)
    }

    function test_longPressShowsLoupeAndMovesCaret() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        f.forceActiveFocus()
        f.cursorPosition = 11
        settle()
        const p = posPoint(f, 3)
        mousePress(f, p.x, p.y)
        wait(600)
        verify(f.interaction.loupe.shown, "loupe after the long press")
        compare(find(f.interaction.loupe, "loupe").visible, true)
        compare(f.interaction.dragMode, "caret")
        const q = posPoint(f, 8)
        mouseMove(f, (p.x + q.x) / 2, p.y)
        mouseMove(f, q.x, q.y)
        compare(f.cursorPosition, 8)
        mouseRelease(f, q.x, q.y)
        tryVerify(() => !f.interaction.loupe.shown)
        compare(f.cursorPosition, 8, "caret moved")
        tryVerify(() => f.interaction.menu.shown, 1000, "caret menu after a long press")
        verify(KitHaptics.eventCount > 0)
    }

    function test_caretDragWithoutDelay() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        f.forceActiveFocus()
        f.cursorPosition = 5
        settle()
        const p = posPoint(f, 5)
        mousePress(f, p.x, p.y)
        const q = posPoint(f, 9)
        mouseMove(f, p.x + 6, p.y)
        mouseMove(f, q.x, q.y)
        compare(f.interaction.dragMode, "caret")
        verify(f.interaction.loupe.shown)
        compare(f.cursorPosition, 9)
        mouseRelease(f, q.x, q.y)
        tryVerify(() => !f.interaction.loupe.shown)
    }

    function test_textAreaVerticalDragScrolls() {
        let txt = ""
        for (let i = 0; i < 30; ++i)
            txt += "Line number " + i + "\n"
        const a = createTemporaryObject(areaComp, tc, { text: txt })
        const flick = a.contentFlickable
        verify(flick.contentHeight > flick.height)
        mousePress(a, 100, 100)
        for (let i = 1; i <= 12; ++i) {
            wait(16)
            mouseMove(a, 100, 100 - i * 8)
        }
        mouseRelease(a, 100, 4)
        verify(flick.contentY > 20, "scrolled: " + flick.contentY)
        compare(a.selectionStart, a.selectionEnd, "no selection")
        verify(!a.interaction.loupe.shown)
    }

    function test_readOnlySelection() {
        const a = createTemporaryObject(areaComp, tc, { text: "read only words", readOnly: true })
        const p = a.editor.positionToRectangle(6)
        const q = a.editor.mapToItem(a, p.x + 4, p.y + p.height / 2)
        mousePress(a, q.x, q.y)
        wait(600)
        mouseRelease(a, q.x, q.y)
        compare(a.selectedText, "only")
        verify(a.interaction.handlesVisible)
        tryVerify(() => a.interaction.menu.shown)
        compare(a.interaction.menu.itemTitles, ["Copy", "Select All"])
        settle()
        mouseClick(a, 300, 100)
        compare(a.selectedText, "", "tap elsewhere clears")
    }

    // ------------------------------------------------------------------ K10 edit menu
    function test_caretMenuItems() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello" })
        tap(f, 5)
        settle()
        tap(f, 5)                 // on the caret: toggles the menu
        tryVerify(() => f.interaction.menu.shown)
        compare(f.interaction.menu.itemTitles, ["Select", "Select All"])
        const m = find(f.interaction.menu, "editMenu")
        verify(m.visible)
        settle()
        tap(f, 5)
        verify(!f.interaction.menu.shown, "second tap on the caret hides it")
    }

    function test_copyThenPaste() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        doubleTap(f, 2)
        compare(f.selectedText, "hello")
        tryVerify(() => f.interaction.menu.shown)
        compare(f.interaction.menu.itemTitles, ["Cut", "Copy", "Select All"])
        const copy = find(f.interaction.menu, "editMenu_copy")
        mouseClick(copy)
        compare(KitClipboard.text, "hello")
        compare(f.selectedText, "hello", "selection stays after Copy")
        verify(!f.interaction.menu.shown)
        settle()
        tap(f, 11)                       // collapse the selection
        settle()
        tap(f, 11)                       // caret menu
        tryVerify(() => f.interaction.menu.shown)
        compare(f.interaction.menu.itemTitles, ["Select", "Select All", "Paste"])
        mouseClick(find(f.interaction.menu, "editMenu_paste"))
        compare(f.text, "hello worldhello")
        compare(f.cursorPosition, 16)
        verify(!f.interaction.menu.shown)
    }

    function test_cutAndSelectAll() {
        const f = createTemporaryObject(fieldComp, tc, { text: "one two" })
        doubleTap(f, 1)
        tryVerify(() => f.interaction.menu.shown)
        f.interaction.perform("selectAll")
        compare(f.selectedText, "one two")
        verify(f.interaction.menu.shown)
        compare(f.interaction.menu.itemTitles, ["Cut", "Copy"], "no Select All when all is selected")
        mouseClick(find(f.interaction.menu, "editMenu_cut"))
        compare(f.text, "")
        compare(KitClipboard.text, "one two")
        f.interaction.perform("paste")
        compare(f.text, "one two")
        f.cursorPosition = 7
        f.interaction.perform("select")
        compare(f.selectedText, "two")
    }

    function test_secureFieldHasNoCopy() {
        const f = createTemporaryObject(fieldComp, tc, { text: "secret", contentType: "password" })
        f.forceActiveFocus()
        f.selectAll()
        f.interaction.showMenu()
        verify(!f.interaction.menu.shown, "nothing to offer with an empty clipboard")
        KitClipboard.text = "pw"
        f.interaction.showMenu()
        tryVerify(() => f.interaction.menu.shown)
        compare(f.interaction.menu.itemTitles, ["Paste"])
    }

    function test_menuPlacement() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world", y: 300 })
        doubleTap(f, 8)
        tryVerify(() => f.interaction.menu.shown)
        const m = find(f.interaction.menu, "editMenu")
        const sel = f.editor.mapToItem(null, 0, f.editor.positionToRectangle(6).y)
        const menuBottom = m.mapToItem(null, 0, m.height).y
        verify(menuBottom <= sel.y - 7, "above the selection: " + menuBottom + " vs " + sel.y)
        f.interaction.closeMenu()
        f.y = 20
        wait(50)
        f.interaction.showMenu()
        const sel2 = f.editor.mapToItem(null, 0, f.editor.positionToRectangle(6).y + f.editor.positionToRectangle(6).height)
        const menuTop = m.mapToItem(null, 0, 0).y
        verify(menuTop >= sel2.y + 7, "below when the selection is near the window top: " + menuTop + " vs " + sel2.y)
        verify(m.x >= 8 && m.x + m.width <= tc.width - 8)
        // Reopening after a close fades back in fully.
        f.interaction.closeMenu()
        wait(250)
        f.interaction.showMenu()
        tryCompare(m, "opacity", 1, 1000)
        f.interaction.closeMenu()
        tryVerify(() => !f.interaction.menu.visible)
    }

    function test_menuOverflow() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world", y: 300,
            shareEnabled: true,
            extraActions: [{ id: "lookup", text: "Look Up Something" }, { id: "translate", text: "Translate Text" }] })
        const spy = createTemporaryObject(spyComp, tc, { target: f, signalName: "actionTriggered" })
        KitClipboard.text = "x"
        doubleTap(f, 2)
        tryVerify(() => f.interaction.menu.shown)
        verify(f.interaction.menu.overflow)
        const more = find(f.interaction.menu, "editMenuMore")
        verify(more.visible)
        const m = find(f.interaction.menu, "editMenu")
        verify(m.width <= tc.width - 16)
        mouseClick(more)
        tryVerify(() => find(f.interaction.menu, "editMenu_translate") !== null)
        compare(m.height, 7 * 44, "expanded into a list")
        mouseClick(find(f.interaction.menu, "editMenu_translate"))
        compare(spy.count, 1)
        compare(spy.signalArguments[0][0], "translate")
    }

    function test_menuDismissal() {
        const f = createTemporaryObject(fieldComp, tc, { text: "hello world" })
        doubleTap(f, 2)
        tryVerify(() => f.interaction.menu.shown)
        mouseClick(tc, 200, 700)        // tap outside
        verify(!f.interaction.menu.shown)
        f.interaction.showMenu()
        verify(f.interaction.menu.shown)
        keyClick(Qt.Key_Escape)
        verify(!f.interaction.menu.shown)
        f.interaction.showMenu()
        keyClick(Qt.Key_X)              // typing
        verify(!f.interaction.menu.shown)
    }

    // ------------------------------------------------------------------ K18 keyboard-aware scrolling
    Component {
        id: formComp
        Item {
            width: 393
            height: 807
            property alias flick: flick
            property alias column: column
            Flickable {
                id: flick
                anchors.fill: parent
                contentHeight: column.height
                Column {
                    id: column
                    width: parent.width
                    Repeater {
                        model: 10
                        Item {
                            width: 393
                            height: 100
                            KitTextField { y: 28; x: 16; width: 361; style: "rounded"; placeholder: "Field " + index; returnKey: "next" }
                        }
                    }
                }
            }
        }
    }
    function test_caretKeptVisibleWhenWindowShrinks() {
        const form = createTemporaryObject(formComp, tc)
        const last = form.column.children[9].children[0]
        last.forceActiveFocus()
        tryVerify(() => !form.flick.moving)
        wait(50)
        form.height = 807 - 323
        const visible = () => {
            const r = last.mapToItem(form.flick, 0, 0)
            return r.y >= 0 && r.y + last.height <= form.flick.height
        }
        tryVerify(visible, 2000, "focused field scrolled above the keyboard")
        const r = last.mapToItem(form.flick, 0, 0)
        verify(form.flick.height - (r.y + last.height) >= 0)
        // Return walks the fields.
        const ninth = form.column.children[8].children[0]
        ninth.forceActiveFocus()
        keyClick(Qt.Key_Return)
        verify(last.editing)
    }
}
