// The engine with an owner that answers later (a Wayland client): what it sends, how it
// follows the client's reports of the text around the caret, and when a deletion may go
// out as "delete surrounding text" instead of Backspace key presses.
import QtQuick
import QtTest
import Tessera.Core
import Tessera.Keyboard

Item {
    id: root
    width: 393
    height: 851

    KeyboardEngine {
        id: engine
        width: 393
        asynchronous: true
        contextKnown: true
        property var out: []
        onCommitText: (text) => out.push("commit:" + text)
        onDeleteBackward: (count, presses) => out.push("delete:" + count + ":" + presses + ":" + (surroundingDeleteSafe() ? "surrounding" : "keys"))
        onKeyAction: (key, modifiers) => out.push("key:" + key)
    }

    TestCase {
        name: "KeyboardAsync"
        when: windowShown

        // The client reports its text: both properties change, as one update.
        function report(text, cursor) {
            engine.surroundingText = text
            engine.cursorPosition = cursor === undefined ? text.length : cursor
            engine.anchorPosition = engine.cursorPosition
        }
        function taken() {
            var o = engine.out
            engine.out = []
            return o
        }

        function init() {
            engine.hints = Qt.ImhNoAutoUppercase
            report("")
            engine.flush()
            engine.reset()
            engine.flush()
            engine.out = []
        }

        function test_keyGoesOutBeforeTheBarLookup() {
            var before = engine.candidates[0]
            engine.typeText("he")
            compare(taken(), ["commit:h", "commit:e"])
            compare(engine.candidates[0], before, "no lookup inside the key press")
            tryVerify(function() { return engine.candidates[0] === "“he”" }, 1000 * Session.timeoutScale)
        }

        function test_boundaryUsesTheCorrectionForThisWord() {
            engine.hints = Qt.ImhNone
            engine.reset()
            // No time for the deferred lookup: the space must still correct "teh".
            engine.typeText("teh ")
            compare(taken(), ["commit:t", "commit:e", "commit:h", "delete:3:3:keys", "commit:the", "commit: "])
        }

        function test_terminalNeverReportsText() {
            // What a terminal's text input asks for: no completion, no capitals.
            engine.hints = Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            engine.reset()
            engine.typeText("lsx")
            taken()
            verify(!engine.surroundingDeleteSafe(), "nothing echoed: deletions are key presses")
            engine.typeText("\b")
            compare(taken(), ["delete:1:1:keys"])
            engine.typeText(" -la\n")
            compare(taken(), ["commit: ", "commit:-", "commit:l", "commit:a", "key:" + Qt.Key_Return])
        }

        function test_staleTextOfAnotherClient() {
            // The compositor still holds what the previous client reported.
            report("hello")
            engine.flush()
            engine.reset()
            verify(!engine.surroundingDeleteSafe(), "not before this owner has echoed an edit")
            engine.typeText("ls")
            engine.typeText("\b")
            compare(taken(), ["commit:l", "commit:s", "delete:1:1:keys"])
        }

        function test_echoMakesSurroundingDeleteSafe() {
            engine.typeText("ab")
            verify(!engine.surroundingDeleteSafe())
            report("a")
            engine.flush()
            verify(!engine.surroundingDeleteSafe(), "the second key is still on its way")
            compare(engine.currentWord, "ab", "an echo of an older edit does not take the newer one back")
            report("ab")
            engine.flush()
            verify(engine.surroundingDeleteSafe())
            taken()
            engine.typeText("\b")
            compare(taken(), ["delete:1:1:surrounding"])
        }

        function test_textAndCaretArriveAsOneUpdate() {
            engine.typeText("ab")
            // Text first, caret second: between the two writes the text before the caret is
            // "a" (caret still at 1 from an earlier report), which must not be acted on.
            report("a")
            engine.flush()
            engine.surroundingText = "abc"
            compare(engine.currentWord, "ab")
            engine.cursorPosition = 3
            engine.flush()
            tryCompare(engine, "currentWord", "abc", 1000 * Session.timeoutScale)
        }

        function test_sameTextExpectedTwice() {
            // "fox", delete: "fo" is expected twice (typed, and after the deletion). A late
            // echo of the typed "fo" must not swallow the echo of "fox" that follows it.
            engine.typeText("fox")
            engine.typeText("\b")
            taken()
            report("f"); engine.flush()
            report("fo"); engine.flush()
            compare(engine.currentWord, "fo")
            report("fox"); engine.flush()
            compare(engine.currentWord, "fo", "the echo of an older edit, not a change")
            verify(!engine.surroundingDeleteSafe())
            report("fo"); engine.flush()
            compare(engine.currentWord, "fo")
            verify(engine.surroundingDeleteSafe())
        }

        function test_wordDeletedWithKeysIsFollowedStepByStep() {
            engine.hints = Qt.ImhNone
            engine.reset()
            engine.typeText("teh ")
            taken()
            // The client's reports after each of the three Backspace presses and the rest.
            var states = ["t", "te", "teh", "te", "t", "", "the", "the "]
            for (var i = 0; i < states.length; ++i) {
                report(states[i])
                engine.flush()
                compare(engine.currentWord, "", "report " + i + " (" + states[i] + ") is an echo")
            }
            verify(engine.surroundingDeleteSafe())
        }

        function test_unexpectedReportWaitsForQuiet() {
            engine.typeText("ab")
            report("zz")
            engine.flush()
            compare(engine.currentWord, "ab", "edits are on their way: keep our own text for now")
            tryCompare(engine, "currentWord", "zz", 2000 * Session.timeoutScale)
            // With nothing pending a report is a change by the user and is taken at once.
            report("zz top")
            engine.flush()
            compare(engine.currentWord, "top")
        }
    }
}
