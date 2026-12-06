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
        y: 100
        width: 300
        height: 40
        font.pixelSize: 17
        property int acceptedCount: 0
        onAccepted: acceptedCount++
    }
    TextEdit {
        id: area
        y: 160
        width: 300
        height: 120
        font.pixelSize: 17
        wrapMode: TextEdit.Wrap
    }

    Keyboard { id: keyboard; anchors.fill: parent }

    // Stand-in for the voice module's VoiceEngine (same properties, methods and signals).
    QtObject {
        id: fakeVoice
        property bool available: true
        property string errorString: ""
        property string state: "idle"
        property string heard: "OPEN THE HARBOR MAP"
        property int starts: 0
        property int stops: 0
        property int cancels: 0
        signal partialResult(string text)
        signal finalResult(string text)
        signal errorOccurred(string message)
        function startListening(source: string) { starts++; state = "listening" }
        function stopListening() { stops++; state = "idle"; finalResult(heard) }
        function cancel() { cancels++; state = "idle" }
    }

    TestCase {
        id: tc
        name: "Keyboard"
        when: windowShown

        readonly property var engine: keyboard.engine
        readonly property var view: keyboard.view
        property string lastTapped: ""

        function show(hints, enterKey) {
            keyboard.previewHints = hints === undefined ? Qt.ImhNone : hints
            keyboard.previewEnterKey = enterKey === undefined ? Qt.EnterKeyDefault : enterKey
            keyboard.previewVisible = true
            engine.reset()
            tryVerify(function() { return Math.abs(view.y - (root.height - view.height)) < 0.5 && Math.abs(view.height - engine.totalHeight) < 0.5 },
                      2000 * Session.timeoutScale, "keyboard settled on screen")
        }

        function init() {
            ShellState.reset()
            engine.dictation.voice = null
            engine.dictation.hintMs = 2500
            fakeVoice.available = true
            fakeVoice.errorString = ""
            fakeVoice.state = "idle"
            fakeVoice.starts = 0
            fakeVoice.stops = 0
            fakeVoice.cancels = 0
            field.text = ""
            field.acceptedCount = 0
            area.text = ""
            keyboard.target = field
            keyboard.previewLayer = "letters"
            keyboard.previewReturnAutoEnable = false
            lastTapped = ""
            // Set-up and tear-down slide the keyboard in and out without the spring (about 1.5 s
            // per test otherwise, which put the whole file at the ctest timeout); the tests
            // themselves run with real motion.
            Session.instantAnimations = true
            show()
            Session.instantAnimations = false
        }
        function cleanup() {
            engine.cancelAll()
            keyboard.previewVisible = false
            keyboard.target = null
            Session.instantAnimations = true
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            // Let the slide spring come to rest: a spring still running into the next test's
            // setup can stop Qt's animation driver twice under load ("stopAnimationDriver:
            // driver is not running", a QWARN that fails the test).
            tryVerify(function() { return !view.visible }, 2000 * Session.timeoutScale, "keyboard off screen")
            Session.instantAnimations = false
            ShellState.reset()
        }

        // Point of a key in root coordinates.
        function keyPoint(id, dx, dy) {
            var r = engine.keyRect(id)
            verify(r.width > 0, "key " + id + " exists on layer " + engine.layer)
            return view.content.mapToItem(root, r.x + r.width / 2 + (dx || 0), r.y + r.height / 2 + (dy || 0))
        }
        function tapKey(id) {
            // Real taps on the same key are never closer than the ghost-touch guard (30 ms).
            if (id === lastTapped)
                wait(40)
            lastTapped = id
            var p = keyPoint(id)
            mousePress(root, p.x, p.y)
            mouseRelease(root, p.x, p.y)
        }
        function keyIdFor(c) {
            if (c === " ")
                return "space"
            return c.toLowerCase()
        }
        function type(s) {
            for (var i = 0; i < s.length; ++i)
                tapKey(keyIdFor(s[i]))
        }
        function keyItem(id) {
            wait(0)
            return findChild(view, "key_" + id)
        }

        // ------------------------------------------------------------------ K2 view + layouts

        // The blur is not drawn while the panel slides (it smeared what moves behind it): the
        // glass mix is 0 during the whole slide, in both directions, and 1 once it rests.
        function test_glassStillWhileSliding() {
            compare(view.settled, true)
            compare(view.glassMix, 1)
            keyboard.previewVisible = false
            tryVerify(function() { return !view.settled }, 1000 * Session.timeoutScale, "hiding slide started")
            compare(view.glassMix, 0)
            var flat = findChild(view, "keyboardFlatGlass")
            verify(flat)
            compare(flat.visible, view.blurred)
            // the flat tint is never faded (it sits under the Material, which fades in)
            compare(flat.opacity, 1)
            tryVerify(function() { return !view.visible }, 3000 * Session.timeoutScale, "slid off")
            keyboard.previewVisible = true
            tryVerify(function() { return view.visible && !view.settled }, 1000 * Session.timeoutScale, "show slide started")
            compare(view.glassMix, 0)
            tryVerify(function() { return view.settled }, 3000 * Session.timeoutScale, "slide ended")
            // while the glass fades in the flat tint stays fully opaque under it
            for (var n = 0; n < 300 && view.glassMix < 0.999; ++n) {
                if (flat.visible)
                    compare(flat.opacity, 1)
                wait(16)
            }
            tryCompare(view, "glassMix", 1, 2000 * Session.timeoutScale)
            compare(flat.visible, false)
        }

        function test_hiddenUntilNeeded() {
            keyboard.previewVisible = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            var panel = findChild(keyboard, "inputPanel")
            verify(panel)
            verify(!panel.active)
            verify(!panel.visible, "the stock panel is never drawn")
            compare(ShellState.keyboardVisible, false)
            compare(ShellState.keyboardHeight, 0)
            tryVerify(function() { return !view.visible }, 2000 * Session.timeoutScale)
        }

        // Settings writes sound.keyboardClicks into settings.json; the keyboard follows without a restart.
        // Click sounds are off by default.
        function test_settingsAppKeyboardClicksApplyLive() {
            verify(ExternalSettings.begin())
            compare(keyboard.clicksEnabled, false)
            var before = keyboard.soundCount
            type("a")
            compare(keyboard.soundCount, before, "no click by default")
            ExternalSettings.writeJson("sound.keyboardClicks", true)
            tryCompare(keyboard, "clicksEnabled", true, 3000 * Session.timeoutScale)
            type("b")
            compare(keyboard.lastSound, "letter")
            ExternalSettings.writeJson("sound.keyboardClicks", false)
            tryCompare(keyboard, "clicksEnabled", false, 3000 * Session.timeoutScale)
            before = keyboard.soundCount
            type("c")
            compare(keyboard.soundCount, before, "no click while clicks are off")
            ExternalSettings.end()
        }

        function test_geometry() {
            var q = keyItem("q")
            verify(q)
            fuzzyCompare(q.x, 3, 0.01)
            fuzzyCompare(q.width, 33.3, 0.1)
            fuzzyCompare(q.height, 42, 0.01)
            var p = keyItem("p")
            fuzzyCompare(p.x + p.width, 390, 0.01)
            var a = keyItem("a")
            fuzzyCompare(a.x, 3 + 39.3 / 2, 0.1)
            fuzzyCompare(keyItem("space").width, 191, 0.5)
            fuzzyCompare(keyItem("shift").width, 42, 0.01)
            fuzzyCompare(keyItem("delete").x, 393 - 45, 0.01)
            fuzzyCompare(keyItem("mode").width, 92, 0.01)
            fuzzyCompare(keyItem("return").x, 393 - 95, 0.01)
            // Row tops 6, 60, 114, 168 below the key area top.
            fuzzyCompare(keyItem("q").y - engine.keyAreaTop, 6, 0.01)
            fuzzyCompare(keyItem("a").y - engine.keyAreaTop, 60, 0.01)
            fuzzyCompare(keyItem("z").y - engine.keyAreaTop, 114, 0.01)
            fuzzyCompare(keyItem("space").y - engine.keyAreaTop, 168, 0.01)
            compare(engine.totalHeight, 323)
            compare(ShellState.keyboardHeight, 323)
            compare(ShellState.keyboardVisible, true)
            show(Qt.ImhNoPredictiveText)
            compare(engine.totalHeight, 279)
            compare(ShellState.keyboardHeight, 279)
            verify(!findChild(view, "predictiveBar").visible)
        }

        function test_layers() {
            var letters = "qwertyuiopasdfghjklzxcvbnm"
            for (var i = 0; i < letters.length; ++i)
                verify(engine.keyIndex(letters[i]) >= 0, letters[i])
            compare(keyItem("mode").text, "123")
            engine.layer = "numbers"
            var nums = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "/", ":", ";", "(", ")", "$", "&", "@", "\"", ".", ",", "?", "!", "'"]
            for (i = 0; i < nums.length; ++i)
                verify(engine.keyIndex(nums[i]) >= 0, nums[i])
            compare(keyItem("mode").text, "ABC")
            compare(keyItem("symbols").text, "#+=")
            engine.layer = "symbols"
            var syms = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "=", "_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]
            for (i = 0; i < syms.length; ++i)
                verify(engine.keyIndex(syms[i]) >= 0, syms[i])
            compare(keyItem("symbols").text, "123")
            // Numbers row 3: #+= 44 wide at x 3, five punctuation keys 48 wide, centred.
            fuzzyCompare(engine.keyRect("symbols").width, 44, 0.01)
            fuzzyCompare(engine.keyRect(".").x, (393 - 272) / 2, 0.01)
            fuzzyCompare(engine.keyRect("delete").x, 393 - 47, 0.01)
        }

        // Performance guard: switching layers rebinds the pooled caps instead of destroying
        // and creating every key (5 ms -> 1 ms per switch on the host).
        function test_layerSwitchKeepsTheCaps() {
            var q = keyItem("q")
            var shift = keyItem("shift")
            var created = 0
            var caps = []
            for (var i = 0; i < view.content.children.length; ++i)
                caps.push(view.content.children[i])
            engine.layer = "numbers"
            compare(keyItem("1").text, "1")
            engine.layer = "symbols"
            engine.layer = "letters"
            engine.reset()
            compare(keyItem("q"), q)
            compare(keyItem("shift"), shift)
            for (i = 0; i < view.content.children.length; ++i)
                if (caps.indexOf(view.content.children[i]) < 0)
                    created++
            compare(created, 0)
            // spare caps of the pool are hidden and nameless
            var shown = 0
            for (i = 0; i < view.content.children.length; ++i) {
                var c = view.content.children[i]
                if (c.modelData !== undefined && c.pressedKeys !== undefined) {
                    if (c.visible)
                        shown++
                    else
                        compare(c.objectName, "")
                }
            }
            compare(shown, engine.keys.length)
        }

        function test_modeKeySwitchesOnPress() {
            var p = keyPoint("mode")
            mousePress(root, p.x, p.y)
            compare(engine.layer, "numbers", "switch happens on touch-down")
            mouseRelease(root, p.x, p.y)
            compare(engine.layer, "numbers")
            p = keyPoint("symbols")
            mousePress(root, p.x, p.y)
            compare(engine.layer, "symbols")
            mouseRelease(root, p.x, p.y)
            p = keyPoint("mode")
            mousePress(root, p.x, p.y)
            compare(engine.layer, "letters")
            mouseRelease(root, p.x, p.y)
            compare(field.text, "")
        }

        function test_noDeadZones_data() {
            return [ { tag: "letters", layer: "letters", hints: Qt.ImhNone },
                     { tag: "numbers", layer: "numbers", hints: Qt.ImhNone },
                     { tag: "symbols", layer: "symbols", hints: Qt.ImhNone },
                     { tag: "email", layer: "letters", hints: Qt.ImhEmailCharactersOnly },
                     { tag: "url", layer: "letters", hints: Qt.ImhUrlCharactersOnly },
                     { tag: "decimalPad", layer: "letters", hints: Qt.ImhFormattedNumbersOnly } ]
        }
        function test_noDeadZones(data) {
            show(data.hints)
            engine.layer = data.layer
            var top = engine.keyAreaTop
            var misses = 0
            for (var y = top; y <= top + engine.keyAreaHeight; y += 2) {
                for (var x = 0; x <= root.width; x += 2) {
                    if (engine.keyAt(x, y) < 0) {
                        misses++
                        if (misses < 4)
                            console.log("dead point", x, y - top)
                    }
                }
            }
            compare(misses, 0)
        }

        function test_homeIndicatorZoneIsNotTouchable() {
            var area = findChild(view, "keyboardTouchArea")
            verify(area)
            var bottom = area.mapToItem(root, 0, area.height).y
            verify(bottom <= root.height - Theme.homeIndicatorHeight + 0.5, "touch area ends above the home indicator: " + bottom)
            compare(engine.regionAt(196, engine.totalHeight - 5), "none")
            // A press there does not hit the hide button or anything else.
            mousePress(root, root.width - 42, root.height - 6)
            compare(engine.pressedKeys.length, 0)
            verify(!engine.stripRightPressed)
            mouseRelease(root, root.width - 42, root.height - 6)
            verify(keyboard.presented)
        }

        function test_darkAndLightFills() {
            var cap = findChild(keyItem("q"), "cap")
            compare(cap.color.toString(), "#ffffff")
            compare(findChild(keyItem("q"), "label").color.toString(), "#000000")
            ShellState.darkMode = true
            compare(cap.color.toString(), "#404040")
            compare(findChild(keyItem("q"), "label").color.toString(), "#ffffff")
            ShellState.darkMode = false
            keyboard.forceDark = true
            compare(cap.color.toString(), "#404040")
            keyboard.forceDark = false
            compare(cap.color.toString(), "#ffffff")
            // The search overlay is a dark veil whatever the system appearance.
            ShellState.searchOpen = true
            compare(cap.color.toString(), "#404040")
            ShellState.searchOpen = false
            compare(cap.color.toString(), "#ffffff")
        }

        function test_accessibilityNames() {
            compare(keyItem("delete").Accessible.name, "Delete")
            compare(keyItem("space").Accessible.name, "Space")
            compare(keyItem("mode").Accessible.name, "Numbers")
            compare(keyItem("shift").Accessible.name, "Shift")
            verify(findChild(view, "emojiButton"))
            compare(findChild(view, "micButton").Accessible.name, "Dictate")
        }

        // ------------------------------------------------------------------ K3 touch model

        function test_slideCorrection() {
            engine.reset()
            var q = keyPoint("q"), w = keyPoint("w")
            mousePress(root, q.x, q.y)
            mouseMove(root, (q.x + w.x) / 2, q.y)
            mouseMove(root, w.x, w.y)
            compare(engine.previewText.toLowerCase(), "w", "preview follows the finger")
            mouseRelease(root, w.x, w.y)
            compare(field.text, "W", "commit on lift, using the key under the finger (auto-capitalised)")
        }

        function test_rollover() {
            field.text = "x"
            field.cursorPosition = 1
            var a = keyPoint("a"), s = keyPoint("s")
            var t = touchEvent(root)
            t.press(0, root, a.x, a.y).commit()
            compare(field.text, "x")
            t.stationary(0).press(1, root, s.x, s.y).commit()
            compare(field.text, "xa", "the first key commits when the second finger lands")
            t.release(0, root, a.x, a.y).stationary(1).commit()
            compare(field.text, "xa", "the rolled-over touch is dead")
            t.release(1, root, s.x, s.y).commit()
            compare(field.text, "xas")
        }

        function test_cancelAbovePanel() {
            field.text = "x"
            field.cursorPosition = 1
            var g = keyPoint("g")
            var top = view.mapToItem(root, 0, 0).y
            mousePress(root, g.x, g.y)
            mouseMove(root, g.x, top - 10)
            mouseMove(root, g.x, top - 30)
            mouseRelease(root, g.x, top - 30)
            compare(field.text, "x")
        }

        function test_previewOnPress() {
            var preview = findChild(view, "keyPreview")
            verify(preview)
            verify(!preview.visible)
            var ids = ["q", "p", "g"]
            for (var i = 0; i < ids.length; ++i) {
                var p = keyPoint(ids[i])
                mousePress(root, p.x, p.y)
                verify(preview.visible, ids[i])
                var r = preview.mapToItem(root, 0, 0)
                verify(r.x >= 2 - 0.01 && r.x + preview.width <= root.width - 2 + 0.01, ids[i] + " preview inside the screen: " + r.x)
                verify(r.y < keyPoint(ids[i]).y - 42, "head above the key")
                compare(findChild(view, "keyPreviewText").text.toLowerCase(), ids[i])
                mouseRelease(root, p.x, p.y)
                verify(!preview.visible)
                wait(40)
            }
            var fn = ["delete", "shift", "space", "mode"]
            for (i = 0; i < fn.length; ++i) {
                p = keyPoint(fn[i])
                mousePress(root, p.x, p.y)
                verify(!preview.visible, fn[i] + " has no preview")
                mouseRelease(root, p.x, p.y)
                wait(40)
            }
        }

        function test_pressedFill() {
            var q = keyItem("q")
            var cap = findChild(q, "cap")
            var p = keyPoint("q")
            mousePress(root, p.x, p.y)
            compare(cap.color.toString(), "#c9ccd2")
            mouseRelease(root, p.x, p.y)
            compare(cap.color.toString(), "#ffffff")
        }

        // Key haptics are off by default; Settings can turn them on.
        function test_hapticsFollowSetting() {
            verify(ExternalSettings.begin())
            tryCompare(keyboard, "hapticsEnabled", false, 3000 * Session.timeoutScale)
            var n = Haptics.eventCount
            type("a")
            compare(Haptics.eventCount, n, "keyboard haptics default off")
            ExternalSettings.writeJson("keyboard.haptics", true)
            tryCompare(keyboard, "hapticsEnabled", true, 3000 * Session.timeoutScale)
            type("b")
            verify(Haptics.eventCount > n)
            compare(Haptics.lastEvent, "selection")
            ExternalSettings.end()
            tryCompare(keyboard, "hapticsEnabled", false, 3000 * Session.timeoutScale)
        }

        // ------------------------------------------------------------------ K4 shift, auto-cap, delete, space

        function test_autoCapitalisation() {
            compare(engine.shiftState, "shifted", "empty field: shifted on show")
            type("hi")
            compare(field.text, "Hi")
            compare(engine.shiftState, "off")
            engine.layer = "numbers"
            tapKey(".")
            tapKey("space")
            compare(field.text, "Hi. ")
            compare(engine.shiftState, "shifted")
            // Moving the caret to a place where the rule no longer holds turns it off.
            field.cursorPosition = 1
            compare(engine.shiftState, "off")
            field.cursorPosition = field.text.length
            compare(engine.shiftState, "shifted")
            show(Qt.ImhNoAutoUppercase)
            compare(engine.shiftState, "off")
        }

        function test_capsLock() {
            compare(engine.shiftState, "shifted")
            tapKey("shift")
            compare(engine.shiftState, "off")
            wait(400)
            tapKey("shift")
            compare(engine.shiftState, "shifted")
            wait(80)
            tapKey("shift")   // second tap within 350 ms
            compare(engine.shiftState, "capsLock")
            compare(keyItem("shift").state, "capsLock")
            type("ab")
            compare(field.text, "AB")
            compare(engine.shiftState, "capsLock", "caps lock stays")
            tapKey("shift")
            compare(engine.shiftState, "off")
        }

        function test_shiftSlideGesture() {
            field.text = "x "
            field.cursorPosition = 2
            tapKey("shift")
            if (engine.shiftState !== "off") { wait(400); tapKey("shift") }
            compare(engine.shiftState, "off")
            var s = keyPoint("shift"), k = keyPoint("k")
            wait(400)
            mousePress(root, s.x, s.y)
            compare(engine.shiftState, "shifted")
            mouseMove(root, (s.x + k.x) / 2, (s.y + k.y) / 2)
            mouseMove(root, k.x, k.y)
            mouseRelease(root, k.x, k.y)
            compare(field.text, "x K")
            compare(engine.shiftState, "off")
        }

        function test_autoReturnFromNumbers() {
            field.text = "a"
            field.cursorPosition = 1
            tapKey("mode")
            compare(engine.layer, "numbers")
            tapKey("5")
            compare(engine.layer, "numbers", "digits stay on numbers")
            tapKey("space")
            compare(engine.layer, "letters", "space returns to letters")
            compare(field.text, "a5 ")
            tapKey("mode")
            tapKey("'")
            compare(engine.layer, "letters", "apostrophe returns to letters")
            // Not when the field prefers numbers.
            show(Qt.ImhPreferNumbers)
            compare(engine.layer, "numbers")
            tapKey("space")
            compare(engine.layer, "numbers")
        }

        function test_modeSlideGesture() {
            field.text = "a"
            field.cursorPosition = 1
            var m = keyPoint("mode")
            mousePress(root, m.x, m.y)
            compare(engine.layer, "numbers")
            var seven = keyPoint("7")
            mouseMove(root, (m.x + seven.x) / 2, (m.y + seven.y) / 2)
            mouseMove(root, seven.x, seven.y)
            mouseRelease(root, seven.x, seven.y)
            compare(field.text, "a7")
            compare(engine.layer, "letters")
        }

        function test_deleteTapAndRepeat() {
            field.text = "one two three four five six"
            field.cursorPosition = field.text.length
            tapKey("delete")
            compare(field.text, "one two three four five si")
            wait(40)
            var d = keyPoint("delete")
            mousePress(root, d.x, d.y)
            wait(1000)
            var afterChars = field.text.length
            verify(afterChars < 26 && afterChars >= 26 - 8, "character repeat: " + afterChars)
            wait(1600)
            mouseRelease(root, d.x, d.y)
            // 2.6 s held: ~16 characters, then whole words.
            verify(field.text.length < 26 - 17, "word deletion after 2 s: '" + field.text + "'")
            var len = field.text.length
            wait(300)
            compare(field.text.length, len, "lift stops")
        }

        function test_deleteSelection() {
            field.text = "hello world"
            field.select(0, 5)
            tapKey("delete")
            compare(field.text, " world")
        }

        function test_deleteEmojiCluster() {
            field.text = "a\u{1F44D}\u{1F3FD}"
            field.cursorPosition = field.text.length
            tapKey("delete")
            compare(field.text, "a")
        }

        function test_doubleSpaceFullStop() {
            field.text = "word"
            field.cursorPosition = 4
            engine.reset()
            tapKey("space")
            wait(100)
            tapKey("space")
            compare(field.text, "word. ")
            compare(engine.shiftState, "shifted")
            // Slower than 600 ms: two spaces.
            field.text = "more"
            field.cursorPosition = 4
            engine.reset()
            tapKey("space")
            wait(700)
            tapKey("space")
            compare(field.text, "more  ")
            // Off in email fields.
            show(Qt.ImhEmailCharactersOnly)
            field.text = "a"
            field.cursorPosition = 1
            tapKey("space")
            wait(50)
            tapKey("space")
            compare(field.text, "a  ")
        }

        // ------------------------------------------------------------------ K5 types and return key

        function test_keyboardTypes_data() {
            return [
                { tag: "number pad", hints: Qt.ImhDigitsOnly, type: "numberPad", has: ["1", "5", "0", "delete"], not: ["space", "return", "decimal"] },
                { tag: "decimal pad", hints: Qt.ImhFormattedNumbersOnly, type: "decimalPad", has: ["1", "0", "decimal", "delete"], not: ["space"] },
                { tag: "phone pad", hints: Qt.ImhDialableCharactersOnly, type: "phonePad", has: ["1", "0", "phoneSymbols", "delete"], not: ["space"] },
                { tag: "email", hints: Qt.ImhEmailCharactersOnly, type: "email", has: ["space", "at", "dot", "q"], not: [] },
                { tag: "url", hints: Qt.ImhUrlCharactersOnly, type: "url", has: ["space", "dot", "q"], not: ["at", "dotcom", "slash"] },
                { tag: "default", hints: Qt.ImhNone, type: "default", has: ["space", "q"], not: ["at", "dotcom"] }
            ]
        }
        function test_keyboardTypes(data) {
            show(data.hints)
            compare(engine.keyboardType, data.type)
            for (var i = 0; i < data.has.length; ++i)
                verify(engine.keyIndex(data.has[i]) >= 0, "has " + data.has[i])
            for (i = 0; i < data.not.length; ++i)
                compare(engine.keyIndex(data.not[i]), -1, "no " + data.not[i])
            if (data.type.indexOf("Pad") > 0) {
                compare(engine.totalHeight, 279)
                verify(!findChild(view, "emojiButton").visible)
                verify(!findChild(view, "micButton").visible)
                fuzzyCompare(engine.keyRect("1").width, (393 - 34) / 3, 0.05)
                compare(engine.keyRect("1").height, 46)
            }
        }

        function test_urlKeysGeometry() {
            // Address fields: 123, a wide space bar, ".", return (no "/": it is on the 123 layer).
            show(Qt.ImhUrlCharactersOnly)
            fuzzyCompare(engine.keyRect("space").width, 143, 0.05)
            compare(engine.keyIndex("slash"), -1)
            fuzzyCompare(engine.keyRect("dot").width, 42, 0.05)
            show(Qt.ImhEmailCharactersOnly)
            fuzzyCompare(engine.keyRect("space").width, 95, 0.05)
            show(Qt.ImhNone, Qt.EnterKeySearch)
            compare(engine.keyboardType, "webSearch")
            fuzzyCompare(engine.keyRect("space").width, 143, 0.05)
            verify(engine.keyIndex("dot") >= 0)
        }

        function test_phonePadPages() {
            show(Qt.ImhDialableCharactersOnly)
            field.text = ""
            tapKey("phoneSymbols")
            compare(engine.layer, "phone2")
            tapKey("#")
            compare(field.text, "#")
            tapKey("phoneDigits")
            compare(engine.layer, "letters")
            // Long-press 0 dials "+".
            var z = keyPoint("0")
            mousePress(root, z.x, z.y)
            wait(600)
            mouseRelease(root, z.x, z.y)
            compare(field.text, "#+")
            tapKey("2")
            compare(field.text, "#+2")
            compare(keyItem("2").modelData.sub, "ABC")
        }

        function test_returnKeyLabels_data() {
            return [ { tag: "default", key: Qt.EnterKeyDefault, label: "", action: false },
                     { tag: "done", key: Qt.EnterKeyDone, label: "Done", action: true },
                     { tag: "go", key: Qt.EnterKeyGo, label: "Go", action: true },
                     { tag: "search", key: Qt.EnterKeySearch, label: "Search", action: true },
                     { tag: "send", key: Qt.EnterKeySend, label: "Send", action: true },
                     { tag: "next", key: Qt.EnterKeyNext, label: "Next", action: false },
                     { tag: "previous", key: Qt.EnterKeyPrevious, label: "Prev", action: false } ]
        }
        function test_returnKeyLabels(data) {
            field.text = "x"
            show(Qt.ImhNone, data.key)
            var ret = keyItem("return")
            compare(ret.text, data.label)
            compare(ret.actionStyle, data.action)
            if (data.action)
                compare(findChild(ret, "cap").color, Theme.accent)
        }

        // With the virtual keyboard's input context (the phone) the Enter key type comes from
        // the focused field; QInputMethod.queryFocusObject is not callable from QML.
        function test_focusQueryReadsTheFocusedField() {
            field.EnterKey.type = Qt.EnterKeySearch
            field.forceActiveFocus()
            verify(field.activeFocus)
            compare(engine.focusQuery(Qt.ImEnterKeyType), Qt.EnterKeySearch)
            field.EnterKey.type = Qt.EnterKeyGo
            compare(engine.focusQuery(Qt.ImEnterKeyType), Qt.EnterKeyGo)
            field.EnterKey.type = Qt.EnterKeyDefault
            field.focus = false
        }

        function test_returnAutoEnable() {
            field.text = ""
            show(Qt.ImhNone, Qt.EnterKeySearch)
            verify(!engine.returnEnabled, "empty search field: return disabled")
            verify(!keyItem("return").actionStyle)
            tapKey("return")
            compare(field.acceptedCount, 0)
            type("a")
            verify(engine.returnEnabled)
            tapKey("return")
            compare(field.acceptedCount, 1)
            // Explicit auto-enable for a plain return key.
            field.text = ""
            keyboard.previewReturnAutoEnable = true
            show(Qt.ImhNone, Qt.EnterKeyDone)
            verify(!engine.returnEnabled)
        }

        function test_returnInMultiLine() {
            keyboard.target = area
            show(Qt.ImhMultiLine, Qt.EnterKeySend)
            compare(keyItem("return").text, "", "multi-line shows the return glyph")
            type("hi")
            tapKey("return")
            compare(area.text, "Hi\n")
            compare(engine.shiftState, "shifted", "new line capitalises")
        }

        // The caps of the first row stay inside the panel's rounded corners, with and
        // without the predictive bar above them (letters, numbers, pads), on several widths.
        function test_topRowInsidePanel_data() {
            return [
                { tag: "bar", hints: Qt.ImhNone, layer: "letters", bar: true },
                { tag: "no bar", hints: Qt.ImhNoPredictiveText, layer: "letters", bar: false },
                { tag: "no bar numbers", hints: Qt.ImhNoPredictiveText, layer: "numbers", bar: false },
                { tag: "password", hints: Qt.ImhHiddenText | Qt.ImhNoPredictiveText, layer: "letters", bar: false },
                { tag: "number pad", hints: Qt.ImhDigitsOnly, layer: "letters", bar: false },
                { tag: "phone pad", hints: Qt.ImhDialableCharactersOnly, layer: "letters", bar: false }
            ]
        }
        function test_topRowInsidePanel(data) {
            var widths = [393, 360, 412]
            for (var w = 0; w < widths.length; ++w) {
                root.width = widths[w]
                show(data.hints)
                if (data.layer !== "letters")
                    engine.layer = data.layer
                compare(engine.barVisible, data.bar)
                var panel = findChild(view, "keyboardMaterial")
                verify(panel)
                var R = panel.radius
                var keys = engine.keys
                var checked = 0
                for (var i = 0; i < keys.length; ++i) {
                    var k = keys[i]
                    if (!k.cap || k.row !== 0)
                        continue
                    var cap = findChild(keyItem(k.id), "cap")
                    verify(cap, k.id)
                    var r = cap.radius
                    // The points of the cap's two upper corner arcs that reach furthest out.
                    var d = r * (1 - Math.SQRT1_2)
                    var pts = [Qt.point(k.x + d, k.y + d), Qt.point(k.x + k.width - d, k.y + d)]
                    for (var j = 0; j < pts.length; ++j) {
                        var p = view.content.mapToItem(view, pts[j].x, pts[j].y)
                        verify(p.y >= 2, k.id + " below the panel's top edge: " + p.y)
                        verify(p.x >= 2 && p.x <= view.width - 2, k.id + " inside the panel's sides: " + p.x)
                        // Inside the corner circles, with 2 pt of panel left around the cap.
                        var cx = p.x < R ? R : (p.x > view.width - R ? view.width - R : p.x)
                        if (p.y < R && cx !== p.x) {
                            var dist = Math.sqrt((p.x - cx) * (p.x - cx) + (p.y - R) * (p.y - R))
                            verify(dist <= R - 2, k.id + " at width " + widths[w] + " stands " + (dist - R).toFixed(1)
                                   + " pt over the panel's corner (radius " + R + ")")
                        }
                        checked++
                    }
                }
                verify(checked >= 6, "first row checked: " + checked)
                keyboard.previewVisible = false
                Session.instantAnimations = true
                tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
                Session.instantAnimations = false
            }
            root.width = 393
        }

        function test_secureField() {
            show(Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase)
            verify(engine.secure)
            compare(engine.totalHeight, 279)
            verify(!findChild(view, "emojiButton").visible)
            verify(!findChild(view, "micButton").visible, "no dictation into a password")
            engine.dictation.voice = fakeVoice
            var mr = engine.micButtonRect
            var mp = view.content.mapToItem(root, mr.x + mr.width / 2, mr.y + mr.height / 2)
            mouseClick(root, mp.x, mp.y)
            compare(fakeVoice.starts, 0)
            compare(field.text, "")
            compare(engine.shiftState, "off")
            var p = keyPoint("q")
            mousePress(root, p.x, p.y)
            verify(findChild(view, "keyPreview").visible, "secure fields keep key previews")
            mouseRelease(root, p.x, p.y)
        }

        function test_uppercaseOnly() {
            show(Qt.ImhUppercaseOnly)
            compare(engine.shiftState, "capsLock")
            verify(!engine.shiftEnabled)
            type("ab")
            compare(field.text, "AB")
        }

        // ------------------------------------------------------------------ K6 presentation

        function test_writesTargetHeightAtSlideStart() {
            keyboard.previewVisible = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            tryVerify(function() { return !view.visible }, 2000 * Session.timeoutScale)
            keyboard.previewVisible = true
            compare(ShellState.keyboardVisible, true)
            compare(ShellState.keyboardHeight, 323, "target height written at once")
            verify(view.y > root.height - view.height + 1, "still sliding")
            tryVerify(function() { return Math.abs(view.y - (root.height - view.height)) < 0.5 }, 2000 * Session.timeoutScale)
        }

        function test_hideDebounce() {
            keyboard.previewVisible = false
            wait(20)
            keyboard.previewVisible = true
            wait(100)
            verify(keyboard.presented, "focus moving between fields does not hide")
            compare(ShellState.keyboardVisible, true)
        }

        function test_slidesAwayUnderOverlays_data() {
            return [ { tag: "cc", prop: "ccOpen" }, { tag: "nc", prop: "ncOpen" }, { tag: "switcher", prop: "switcherOpen" },
                     { tag: "power", prop: "powerMenuOpen" }, { tag: "locked", prop: "locked" } ]
        }
        function test_slidesAwayUnderOverlays(data) {
            ShellState[data.prop] = true
            tryVerify(function() { return view.y >= root.height || !view.visible }, 2000 * Session.timeoutScale, "slid off screen")
            compare(ShellState.keyboardVisible, true, "the app does not re-layout")
            compare(ShellState.keyboardHeight, 323)
            ShellState[data.prop] = false
            tryVerify(function() { return Math.abs(view.y - (root.height - view.height)) < 0.5 }, 2000 * Session.timeoutScale)
        }

        // A fresh boot is locked under the setup assistant; its Wi-Fi password field (and the
        // lock screen's custom passcode field) must still bring the keyboard up.
        function test_shellFieldShowsKeyboardWhileLocked() {
            var field = createTemporaryQmlObject("import QtQuick; TextInput { width: 200; height: 30 }", root)
            field.forceActiveFocus()
            verify(field.activeFocus)
            ShellState.locked = true
            wait(300)
            fuzzyCompare(view.y, root.height - view.height, 0.5)
            verify(view.visible, "keyboard stays up for a shell field while locked")
            field.focus = false
            root.forceActiveFocus()
            tryVerify(function() { return view.y >= root.height || !view.visible }, 2000 * Session.timeoutScale,
                      "without a shell field, locked hides the keyboard")
            ShellState.locked = false
            tryVerify(function() { return Math.abs(view.y - (root.height - view.height)) < 0.5 }, 2000 * Session.timeoutScale)
        }

        function test_reduceMotionFadesInPlace() {
            keyboard.previewVisible = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            ShellState.reduceMotion = true
            tryVerify(function() { return !view.visible }, 2000 * Session.timeoutScale)
            keyboard.previewVisible = true
            wait(30)
            fuzzyCompare(view.y, root.height - view.height, 0.5)
            verify(view.opacity < 1, "fading in")
            tryCompare(view, "opacity", 1, 1000)
            ShellState.reduceMotion = false
        }

        // ------------------------------------------------------------------ dictation (mic button)

        function micCenter() {
            var m = findChild(view, "micButton")
            verify(m && m.visible, "mic button shown")
            return m.mapToItem(root, m.width / 2, m.height / 2)
        }

        // Taps on the same spot closer than the ghost-touch guard (30 ms) count once.
        function tapAt(x, y) {
            wait(50)
            mouseClick(root, x, y)
        }

        function test_micButtonReplacesHide() {
            verify(!findChild(view, "hideButton"), "no hide-keyboard button any more")
            var m = findChild(view, "micButton")
            var r = engine.micButtonRect
            // Drawn exactly where the engine hit-tests it, at the bottom right.
            var tl = m.mapToItem(view.content, 0, 0)
            fuzzyCompare(tl.x, r.x, 0.01)
            fuzzyCompare(tl.y, r.y, 0.01)
            compare(m.width, r.width)
            compare(m.height, r.height)
            verify(r.x > root.width / 2)
        }

        function test_micTapTogglesDictation() {
            engine.dictation.voice = fakeVoice
            compare(engine.dictation.state, "idle")
            var p = micCenter()
            mousePress(root, p.x, p.y)
            verify(engine.stripRightPressed)
            compare(fakeVoice.starts, 0, "starts on lift, not on touch-down")
            mouseRelease(root, p.x, p.y)
            compare(fakeVoice.starts, 1)
            verify(engine.dictation.listening)
            compare(engine.dictation.state, "listening")
            compare(findChild(view, "micListening").color, KbStyle.micListeningFill)
            compare(findChild(view, "dictationHint").text, "Listening")
            verify(keyboard.presented, "the keyboard stays up")
            fakeVoice.partialResult("OPEN THE")
            compare(findChild(view, "dictationHint").text, "open the")
            // Tap again: stop; the recognised words go into the field.
            tapAt(p.x, p.y)
            compare(fakeVoice.stops, 1)
            verify(!engine.dictation.listening)
            compare(field.text, "Open the harbor map")
            compare(findChild(view, "dictationHint").visible, false)
            // A second dictation is separated by a space.
            tapAt(p.x, p.y)
            fakeVoice.heard = "AND I WAIT"
            tapAt(p.x, p.y)
            compare(field.text, "Open the harbor map and I wait")
            fakeVoice.heard = "OPEN THE HARBOR MAP"
            compare(fakeVoice.starts, 2)
        }

        function test_micOnlyWhenTappedDirectly() {
            engine.dictation.voice = fakeVoice
            var c = micCenter()
            var r = engine.micButtonRect.width / 2
            // Just outside the circle: left, right, and the corners of its square.
            var misses = [[-r - 2, 0], [r + 2, 0], [-r * 0.85, -r * 0.85], [r * 0.85, -r * 0.85],
                          [-r * 0.85, r * 0.85], [r * 0.85, r * 0.85]]
            for (var i = 0; i < misses.length; ++i) {
                var x = c.x + misses[i][0], y = c.y + misses[i][1]
                mousePress(root, x, y)
                verify(!engine.stripRightPressed, "no press at " + misses[i])
                mouseRelease(root, x, y)
                wait(40)
            }
            compare(fakeVoice.starts, 0, "taps beside the button do nothing")
            compare(field.text, "")
            // Inside the edge of the circle still counts.
            tapAt(c.x - r + 2, c.y)
            compare(fakeVoice.starts, 1)
            tapAt(c.x, c.y)
            field.text = ""

            // A drag that starts elsewhere on the strip and ends on the button: nothing.
            var sy = c.y
            mousePress(root, root.width / 2, sy)
            for (var s = 1; s <= 5; ++s)
                mouseMove(root, root.width / 2 + (c.x - root.width / 2) * s / 5, sy)
            mouseRelease(root, c.x, c.y)
            compare(fakeVoice.starts, 1, "a swipe onto the button does not start it")
            // Pressed on the button but released off it (slid away): nothing either.
            mousePress(root, c.x, c.y)
            verify(engine.stripRightPressed)
            for (s = 1; s <= 5; ++s)
                mouseMove(root, c.x - 12 * s, c.y)
            mouseRelease(root, c.x - 60, c.y)
            compare(fakeVoice.starts, 1, "sliding off the button cancels the tap")
            compare(field.text, "")
        }

        function test_micUnavailable() {
            // No speech engine registered (mock shell without the voice module, tests).
            compare(engine.dictation.state, "unavailable")
            engine.dictation.hintMs = 150
            var p = micCenter()
            tapAt(p.x, p.y)
            verify(!engine.dictation.listening)
            compare(findChild(view, "dictationHint").text, "Dictation is not available")
            verify(keyboard.presented)
            compare(field.text, "")
            tryCompare(findChild(view, "dictationHint"), "visible", false, 2000)
            // An engine that is present but cannot listen says why.
            fakeVoice.available = false
            fakeVoice.errorString = "Speech models are not installed"
            engine.dictation.voice = fakeVoice
            compare(engine.dictation.state, "unavailable")
            tapAt(p.x, p.y)
            compare(fakeVoice.starts, 0)
            compare(findChild(view, "dictationHint").text, "Speech models are not installed")
            fakeVoice.available = true
            compare(engine.dictation.state, "idle")
        }

        function test_micErrorAndCancel() {
            engine.dictation.voice = fakeVoice
            var p = micCenter()
            tapAt(p.x, p.y)
            verify(engine.dictation.listening)
            fakeVoice.errorOccurred("The microphone could not be opened")
            verify(!engine.dictation.listening)
            compare(findChild(view, "dictationHint").text, "The microphone could not be opened")
            // Someone else cancels the shared engine (the assistant opens): stop waiting.
            fakeVoice.state = "idle"
            tapAt(p.x, p.y)
            verify(engine.dictation.listening)
            fakeVoice.cancel()
            tryVerify(function() { return !engine.dictation.listening })
            compare(field.text, "")
            // Hiding the keyboard while listening cancels the engine, nothing is typed.
            tapAt(p.x, p.y)
            verify(engine.dictation.listening)
            var before = fakeVoice.cancels
            keyboard.previewVisible = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            compare(fakeVoice.cancels, before + 1)
            verify(!engine.dictation.listening)
            compare(field.text, "")
        }

        // The strip buttons take touches on their circle plus a small margin, not the
        // whole half of the strip: a tap in the empty middle does nothing.
        function test_stripButtonsHitOnlyNearTheirGlyph() {
            var b = findChild(view, "emojiButton")
            verify(b.visible)
            var c = b.mapToItem(root, b.width / 2, b.height / 2)
            var edge = b.mapToItem(root, b.width, 0).x
            function tapAt(x) { mousePress(root, x, c.y); var on = engine.stripLeftPressed || engine.stripRightPressed
                                mouseRelease(root, x, c.y); return on }
            // Just right of the visible circle, further right, and the middle of the strip: nothing.
            for (var x of [edge + 14, edge + 40, root.width / 2 - 2, root.width / 2 + 2]) {
                verify(!tapAt(x), "no strip button pressed at x " + x)
                compare(engine.layer, "letters", "no emoji page from x " + x)
                verify(keyboard.presented)
            }
            // In engine coordinates (the keyboard content): the circle is "left", the gap is not.
            var content = b.parent.parent
            var inC = b.mapToItem(content, b.width / 2, b.height / 2)
            compare(engine.stripButtonAt(inC.x, inC.y), "left")
            compare(engine.stripButtonAt(inC.x + b.width / 2 + 14, inC.y), "")
            // Directly above the button is the mode key, not the emoji button.
            compare(engine.regionAt(c.x, engine.keyAreaTop + engine.keyAreaHeight - 1), "keys")
            // The microphone on the right takes only its own circle (test_micButtonReplacesHide).
            var m = findChild(view, "micButton")
            var mEdge = m.mapToItem(root, 0, 0).x
            verify(!tapAt(mEdge - 14))
            verify(!engine.dictation.listening)
            verify(keyboard.presented)
            // On the circle's edge (inside the margin) it still works.
            verify(tapAt(edge + 4))
            compare(engine.layer, "emoji")
            engine.layer = "letters"
        }

        function test_hideCancelsGestures() {
            var e = keyPoint("e")
            mousePress(root, e.x, e.y)
            wait(600)
            verify(findChild(view, "alternatesStrip").visible)
            keyboard.previewVisible = false
            tryCompare(keyboard, "presented", false, 3000 * Session.timeoutScale)
            verify(!engine.alternatesVisible)
            mouseRelease(root, e.x, e.y)
            compare(field.text, "")
        }

        // ------------------------------------------------------------------ K11 predictive bar

        function test_predictiveAutoCorrection() {
            field.text = "I like "
            field.cursorPosition = field.text.length
            engine.reset()
            type("teh")
            var c1 = findChild(view, "candidate_1")
            compare(c1.text, "the")
            compare(engine.highlightedCandidate, 1)
            compare(findChild(view, "candidate_0").text, "“teh”")
            tapKey("space")
            compare(field.text, "I like the ")
            compare(findChild(view, "candidate_0").text, "“teh”", "revert offered after the correction")
            tapKey("delete")
            compare(field.text, "I like the", "first delete re-opens the word")
            compare(findChild(view, "candidate_0").text, "“teh”")
            var c0 = findChild(view, "candidate_0")
            var p = c0.mapToItem(root, c0.width / 2, c0.height / 2)
            mousePress(root, p.x, p.y)
            mouseRelease(root, p.x, p.y)
            compare(field.text, "I like teh ")
            // Learned: never corrected again.
            type("teh ")
            compare(field.text, "I like teh teh ")
        }

        function test_candidateTapReplacesWord() {
            field.text = ""
            engine.reset()
            type("tomo")
            var slot = -1
            for (var i = 0; i < 3; ++i)
                if (engine.candidates[i].toLowerCase() === "tomorrow")
                    slot = i
            verify(slot > 0, "completion offered: " + engine.candidates)
            var c = findChild(view, "candidate_" + slot)
            var p = c.mapToItem(root, c.width / 2, c.height / 2)
            mousePress(root, p.x, p.y)
            mouseRelease(root, p.x, p.y)
            compare(field.text, "Tomorrow ", "case pattern kept, space added")
        }

        function test_casePreserved() {
            field.text = ""
            engine.reset()
            tapKey("shift")   // off (was auto-shifted)
            wait(400)
            tapKey("shift")
            wait(80)
            tapKey("shift")   // caps lock
            compare(engine.shiftState, "capsLock")
            type("TEH")
            compare(engine.candidates[1], "THE")
            tapKey("space")
            compare(field.text, "THE ")
        }

        function test_noCorrectionWhenDisabled() {
            show(Qt.ImhNoPredictiveText)
            type("teh ")
            compare(field.text, "Teh ")
            show(Qt.ImhEmailCharactersOnly)
            field.text = ""
            type("teh")
            tapKey("space")
            compare(field.text, "teh ")
        }

        function test_secureBarHidden() {
            show(Qt.ImhHiddenText)
            verify(!findChild(view, "predictiveBar").visible)
            compare(engine.totalHeight, 279)
            compare(ShellState.keyboardHeight, 279)
        }

        // ------------------------------------------------------------------ K14 alternates

        function test_alternates() {
            var e = keyPoint("e")
            mousePress(root, e.x, e.y)
            wait(500)
            var strip = findChild(view, "alternatesStrip")
            verify(strip.visible)
            compare(engine.alternates.length, 8, "base + 7")
            compare(engine.alternatesIndex, 0, "base highlighted")
            verify(!findChild(view, "keyPreview").visible, "the strip replaces the preview")
            // e is in the left half: the strip grows to the right.
            verify(engine.alternates[1].x > engine.alternates[0].x)
            mouseMove(root, e.x + 37, e.y)
            mouseMove(root, e.x + 74, e.y)
            compare(engine.alternatesIndex, 2)
            mouseRelease(root, e.x + 74, e.y)
            compare(field.text, "É", "upper-case variant while shifted")
            verify(!strip.visible)
        }

        function test_alternatesGrowLeftAndCancel() {
            field.text = "x"
            field.cursorPosition = 1
            engine.reset()
            var o = keyPoint("o")
            mousePress(root, o.x, o.y)
            wait(500)
            verify(engine.alternatesVisible)
            verify(engine.alternates[1].x < engine.alternates[0].x, "right-half key grows to the left")
            var r = engine.alternatesRect
            verify(r.x >= 3 - 0.01 && r.x + r.width <= root.width - 3 + 0.01)
            mouseMove(root, o.x, o.y + 30)
            mouseMove(root, o.x, o.y + 60 + 21)
            compare(engine.alternatesIndex, -1, "moving down clears the highlight")
            mouseRelease(root, o.x, o.y + 81)
            compare(field.text, "x", "nothing inserted")
        }

        // ------------------------------------------------------------------ K15 trackpad

        function test_trackpad() {
            field.text = "abcdef"
            field.cursorPosition = 0
            var s = keyPoint("space")
            var q = keyItem("q")
            mousePress(root, s.x, s.y)
            wait(600)
            verify(engine.trackpadActive)
            tryCompare(findChild(q, "label"), "opacity", 0, 2000)
            for (var i = 1; i <= 8; ++i) {
                mouseMove(root, s.x + i * 5, s.y)
                wait(16)
            }
            verify(field.cursorPosition > 0, "caret moved right: " + field.cursorPosition)
            mouseRelease(root, s.x + 40, s.y)
            verify(!engine.trackpadActive)
            compare(field.text, "abcdef", "no space inserted")
            tryCompare(findChild(q, "label"), "opacity", 1, 2000)
        }

        function test_trackpadArrowKeysForClients() {
            keyboard.target = null
            var keys = []
            function onKey(k, m) { keys.push(k) }
            engine.keyAction.connect(onKey)
            engine.trackpadArrowKeys = true
            var s = keyPoint("space")
            mousePress(root, s.x, s.y)
            wait(600)
            for (var i = 1; i <= 6; ++i) {
                mouseMove(root, s.x - i * 4, s.y)
                wait(16)
            }
            mouseRelease(root, s.x - 24, s.y)
            engine.keyAction.disconnect(onKey)
            verify(keys.length >= 3, "one Left per 8 pt: " + keys.length)
            compare(keys[0], Qt.Key_Left)
        }

        function test_spaceMovedIsNormalSpace() {
            field.text = "a"
            field.cursorPosition = 1
            var s = keyPoint("space")
            mousePress(root, s.x, s.y)
            mouseMove(root, s.x + 20, s.y)
            wait(600)
            verify(!engine.trackpadActive)
            mouseRelease(root, s.x + 20, s.y)
            compare(field.text, "a ")
        }

        // ------------------------------------------------------------------ K16 emoji

        function test_emojiPage() {
            var b = findChild(view, "emojiButton")
            var p = b.mapToItem(root, b.width / 2, b.height / 2)
            mousePress(root, p.x, p.y)
            mouseRelease(root, p.x, p.y)
            compare(engine.layer, "emoji")
            compare(engine.totalHeight, 323, "same height as letters with bar")
            wait(50)
            var grid = findChild(view, "emojiGrid")
            verify(grid)
            tryVerify(function() { return grid.count > 0 })
            // Tap the first emoji of the first non-recent section.
            var smileys = keyboard.emojiData.sections[1]
            var first = keyboard.emojiData.cells[smileys.start]
            var before = keyboard.emojiData.recent.indexOf(first)
            var food = findChild(view, "emojiCategory_food")
            var fp = food.mapToItem(root, food.width / 2, food.height / 2)
            mouseClick(root, fp.x, fp.y)
            var foodSection = keyboard.emojiData.sections[keyboard.emojiData.sectionIndex("food")]
            tryVerify(function() { return Math.abs(grid.contentX - foodSection.column * 44) < 1 }, 3000, "grid scrolled to food")
            var page = findChild(view, "emojiPage")
            compare(page.currentSection, keyboard.emojiData.sectionIndex("food"))
            // Tap the first food emoji.
            var gp = grid.mapToItem(root, 22, 20)
            mouseClick(root, gp.x, gp.y)
            var foodFirst = keyboard.emojiData.cells[foodSection.start]
            compare(field.text, foodFirst)
            compare(engine.layer, "emoji", "stays on the emoji page")
            verify(keyboard.emojiData.recent.indexOf(foodFirst) >= 0, "frequently used updated")
            // ABC goes back.
            var abc = findChild(view, "emojiAbc")
            var ap = abc.mapToItem(root, abc.width / 2, abc.height / 2)
            mouseClick(root, ap.x, ap.y)
            compare(engine.layer, "letters")
        }

        function test_emojiDelete() {
            field.text = "a\u{1F600}"
            field.cursorPosition = field.text.length
            engine.layer = "emoji"
            wait(50)
            var d = findChild(view, "emojiDelete")
            var p = d.mapToItem(root, d.width / 2, d.height / 2)
            mouseClick(root, p.x, p.y)
            compare(field.text, "a")
        }

        function test_emojiTones() {
            verify(keyboard.emojiData.hasTones("\u{1F44D}"))
            var v = keyboard.emojiData.toneVariants("\u{1F44D}")
            compare(v.length, 6)
            compare(v[3], "\u{1F44D}\u{1F3FD}")
        }

        // ------------------------------------------------------------------ P2 extras

        function test_smartDash() {
            field.text = "a "
            field.cursorPosition = 2
            engine.reset()
            engine.layer = "numbers"
            tapKey("-")
            tapKey("-")
            compare(field.text, "a —")
        }

        function test_sentenceStarters() {
            field.text = ""
            engine.reset()
            compare(engine.candidates[0], "I")
            compare(engine.candidates[1], "The")
        }
    }
}
