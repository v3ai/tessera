// A field that asks for the keyboard before the Keyboard exists (the shell creates its keyboard
// slot after the first frame; a client or the setup assistant can focus a field before that)
// still gets it once the Keyboard is created. Needs the QtVirtualKeyboard platform input
// context plugin (skipped without it): only that plugin remembers the early request.
// Kept apart from tst_keyboard.qml: no Keyboard (and no InputContext) may exist before the test.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Keyboard

Item {
    id: root
    width: 393
    height: 851

    TextInput {
        id: field
        objectName: "earlyField"
        y: 100
        width: 300
        height: 40
        font.pixelSize: 17
    }

    Component {
        id: keyboardComponent
        Keyboard { anchors.fill: parent }
    }

    TestCase {
        name: "KeyboardLate"
        when: windowShown

        function init() {
            ShellState.reset()
            field.text = ""
        }
        function cleanup() {
            Qt.inputMethod.hide()
            field.focus = false
            ShellState.reset()
        }

        function test_requestBeforeTheKeyboardExistsStillShowsIt() {
            if (Session.inputMethodProblem() !== "")
                skip("the qtvirtualkeyboard platform input context plugin is not installed")
            // The field focuses and asks for the keyboard; nothing can show it yet.
            field.forceActiveFocus()
            Qt.inputMethod.show()
            verify(field.activeFocus)
            verify(!Qt.inputMethod.visible, "no panel exists yet")

            const keyboard = createTemporaryObject(keyboardComponent, root)
            verify(keyboard)
            const panel = findChild(keyboard, "inputPanel")
            verify(panel)
            // The early request is picked up when the keyboard loads, not on the field's next change.
            tryCompare(panel, "active", true, 2000 * Session.timeoutScale)
            tryCompare(keyboard, "presented", true, 2000 * Session.timeoutScale)
            compare(ShellState.keyboardVisible, true)

            // Keys reach the early field through the input context (no `target`).
            const view = keyboard.view
            tryVerify(function () {
                return Math.abs(view.y - (root.height - view.height)) < 0.5
            }, 3000 * Session.timeoutScale, "keyboard settled on screen")
            const r = keyboard.engine.keyRect("h")
            verify(r.width > 0)
            const p = view.content.mapToItem(root, r.x + r.width / 2, r.y + r.height / 2)
            mousePress(root, p.x, p.y)
            mouseRelease(root, p.x, p.y)
            tryCompare(field, "text", "H", 2000 * Session.timeoutScale)

            // Hiding still works as usual.
            field.focus = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
        }
    }
}
