// Keyboard - the Tessera on-screen keyboard (docs/specs/keyboard.md). Lives in the shell's
// `keyboard` slot (z 100) and fills the screen; only the panel at the bottom is drawn.
//
// QtVirtualKeyboard's InputPanel stays instantiated but hidden: it keeps the input
// context wired up and its `active` is the single source of truth for "a text field
// wants the keyboard". Keys, previews, the bar and the emoji page are Tessera's own
// (KeyboardView); KeyboardEngine decides what a touch means and its output is routed
// here to InputContext - or, for tests and tools, to an in-process `target` text item.
import QtQuick
import QtQuick.VirtualKeyboard
import Tessera.Core

Item {
    id: root

    // ---- public API (README)
    // Settings > Sounds & Haptics > Keyboard Clicks, live.
    readonly property bool clicksEnabled: LiveSettings.keyboardClicks
    readonly property bool hapticsEnabled: KbSettings.haptics
    // Tool / test hooks: show the keyboard as if a field with these traits were focused.
    property bool previewVisible: false
    property int previewHints: Qt.ImhNone
    property int previewEnterKey: Qt.EnterKeyDefault
    property string previewLayer: "letters"
    property bool previewReturnAutoEnable: false
    // In-process text item (TextInput / TextEdit) that receives the keys instead of the
    // input context, and provides the text around the caret. Tests and tools only.
    property Item target: null
    // Shell fields drawn over dark content may force the dark keyboard.
    property bool forceDark: false
    // Dark keyboard because the focused shell field asks for it (an in-process item with a
    // truthy `keyboardDark` property) or because the search overlay (always a dark veil) is up.
    readonly property bool _fieldDark: {
        var it = typeof InputContext !== "undefined" ? InputContext.inputItem : null
        return ShellState.searchOpen || (it !== null && it !== undefined && it.keyboardDark === true)
    }
    readonly property alias engine: engine
    readonly property alias view: view
    readonly property alias emojiData: emojiData
    // On screen (or sliding there): a field wants the keyboard (debounced).
    readonly property bool presented: _present
    // Hidden for an overlay (Control Center, switcher, ...) without releasing the field.
    readonly property bool overlayHidden: _overlayUp
    // Last key sound requested ("letter" | "delete" | "modifier"), for tests.
    property string lastSound: ""
    property int soundCount: 0

    InputPanel {
        id: panel
        objectName: "inputPanel"
        visible: false
        width: root.width
        y: root.height
    }

    // ---- state
    readonly property bool _fieldActive: panel.active
    readonly property bool _wanted: _fieldActive || previewVisible
    property bool _present: false
    // Locked hides an app's keyboard behind the lock screen, but not the shell's own fields
    // shown while locked: the setup assistant (a fresh boot is locked under it) and the
    // lock screen's custom passcode field.
    readonly property Item _focusItem: root.Window.activeFocusItem
    readonly property bool _shellFieldFocused: _focusItem !== null && _focusItem.shellSurface === undefined
                                               && _focusItem.cursorPosition !== undefined
    readonly property bool _overlayUp: ShellState.ccOpen || ShellState.ncOpen || ShellState.switcherOpen
                                       || ShellState.powerMenuOpen || (ShellState.locked && !_shellFieldFocused)
                                       || ShellState.ccProgress > 0 || ShellState.ncProgress > 0
                                       || ShellState.switcherProgress > 0
    readonly property bool _onScreen: _present && !_overlayUp

    on_WantedChanged: {
        if (_wanted) {
            hideTimer.stop()
            if (!_present) {
                _present = true
                _resetForField()
            }
        } else {
            hideTimer.restart()
        }
    }
    Timer {
        id: hideTimer
        interval: KbMotion.hideDebounce
        onTriggered: if (!root._wanted) root._present = false
    }
    on_PresentChanged: if (!_present) engine.cancelAll()
    on_OverlayUpChanged: if (_overlayUp) engine.cancelAll()
    Component.onCompleted: {
        root._detachInputMethod()
        KbStyle.dark = Qt.binding(function() { return ShellState.darkMode || root.forceDark || root._fieldDark })
        // The shell creates this slot after its first frame. A field may already have asked
        // for the keyboard (a client focused during boot, the setup assistant): the platform
        // input context then remembers the show request, but had no panel to show and does
        // not look again when the InputPanel above registers. Re-query the focused field so
        // that request is honoured now instead of waiting for the field's next change.
        Qt.inputMethod.update(Qt.ImQueryAll)
        if (panel.active)
            console.info("keyboard: a field asked for the keyboard before it existed; showing it now")
        if (_wanted) {
            _present = true
            _resetForField()
        }
    }

    function _resetForField(): void {
        engine.reset()
        if (!panel.active && previewLayer !== "letters")
            engine.layer = previewLayer
    }
    onPreviewLayerChanged: if (previewVisible && !panel.active) engine.layer = previewLayer
    Connections {
        target: typeof InputContext !== "undefined" ? InputContext : null
        ignoreUnknownSignals: true
        function onInputItemChanged() { if (root._present) root._resetForField() }
    }

    // ---- traits of the focused field
    function _query(q: var): var {
        return engine.focusQuery(q)
    }
    readonly property int _hints: panel.active ? InputContext.inputMethodHints : previewHints
    readonly property int _enterKey: {
        if (!panel.active)
            return previewEnterKey
        var dummy = InputContext.inputItem   // re-query when the field changes
        var v = _query(Qt.ImEnterKeyType)
        return v === undefined || v === null ? Qt.EnterKeyDefault : v
    }
    // In-process item that can move its caret from a point (trackpad), if any.
    readonly property Item _textItem: {
        if (target)
            return target
        var it = panel.active ? InputContext.inputItem : null
        return it && typeof it.positionAt === "function" && it.cursorRectangle !== undefined ? it : null
    }

    KeyboardEngine {
        id: engine
        width: root.width
        homeIndicatorHeight: Theme.homeIndicatorHeight
        hints: root._hints
        enterKeyType: root._enterKey
        returnKeyAutoEnable: root.target && root.target.returnKeyAutoEnable !== undefined
                             ? (root.target.returnKeyAutoEnable ? 1 : 0)
                             : (!panel.active && root.previewReturnAutoEnable ? 1 : -1)
        contextKnown: root.target !== null || (panel.active && root._query(Qt.ImSurroundingText) !== undefined)
        // Fields behind the input context (Wayland clients above all) answer later.
        asynchronous: root.target === null
        surroundingText: root.target ? root.target.text : (panel.active ? InputContext.surroundingText : "")
        cursorPosition: root.target ? root.target.cursorPosition : (panel.active ? InputContext.cursorPosition : 0)
        anchorPosition: root.target ? (root.target.selectionStart === root.target.cursorPosition
                                       ? root.target.selectionEnd : root.target.selectionStart)
                                    : (panel.active ? InputContext.anchorPosition : 0)
        languages: KbSettings.languages
        systemDictionary: !Session.mock
        learnedFile: Session.mock || Session.ephemeral ? "" : Session.dataDir + "/keyboard/learned.txt"
        autoCapitalization: KbSettings.autoCapitalization
        autoCorrection: KbSettings.autoCorrection
        capsLockEnabled: KbSettings.capsLock
        predictive: KbSettings.predictive
        characterPreview: KbSettings.characterPreview
        periodShortcut: KbSettings.periodShortcut
        smartPunctuation: KbSettings.smartPunctuation
        trackpadArrowKeys: root._textItem === null

        onCommitText: (text) => root._commit(text)
        onDeleteBackward: (count, presses) => root._deleteBackward(count, presses)
        onKeyAction: (key, modifiers) => root._key(key, modifiers)
        onHideRequested: {
            Qt.inputMethod.hide()
            if (root.previewVisible && !panel.active)
                root.previewVisible = false
        }
        onKeySound: (sound) => root._playSound(sound)
        onHaptic: (kind) => {
            if (!root.hapticsEnabled)
                return
            if (kind === "impact")
                Haptics.impact(Haptics.Light)
            else if (kind === "error")
                Haptics.notification(Haptics.Error)
            else
                Haptics.selection()
        }
        onLanguageSwitched: (name) => { view.spaceText = name; spaceLabelTimer.restart() }
    }

    EmojiData {
        id: emojiData
        file: Session.mock || Session.ephemeral ? "" : Session.dataDir + "/keyboard/emoji-usage.json"
    }

    Timer {
        id: spaceLabelTimer
        interval: KbMotion.languageLabel
        onTriggered: view.spaceText = "space"
    }

    // The platform plugin's own input method (word candidates, "reselect") must stay out of
    // the way: this keyboard does its own prediction. Left attached it turns the word under
    // the caret into a preedit whenever the caret moves (trackpad arrow keys), and the next
    // key then re-commits that text into the client over and over.
    function _detachInputMethod(): void {
        if (typeof InputContext === "undefined" || !InputContext.inputEngine)
            return
        if (InputContext.inputEngine.inputMethod)
            InputContext.inputEngine.inputMethod = null
    }
    Connections {
        target: typeof InputContext !== "undefined" ? InputContext.inputEngine : null
        ignoreUnknownSignals: true
        function onInputMethodChanged() { root._detachInputMethod()
        }
    }

    // ---- output routing
    function _hasTarget(): bool { return target !== null }
    function _commit(text: var): void {
        if (target) {
            if (target.selectionStart !== target.selectionEnd)
                target.remove(target.selectionStart, target.selectionEnd)
            target.insert(target.cursorPosition, text)
            return
        }
        if (!panel.active)
            return
        if (root._qtKeys()) {
            // Text a key event cannot carry: Qt's text items insert a key's text only when
            // it starts with a printable character, which no half of a surrogate pair is
            // (emoji). It goes to the client as an input method event of our own making.
            if (/[\uD800-\uDFFF]/.test(text) && engine.commitToQtClient(text))
                return
            // A Qt client on qt_text_input_method_v1. Qt's compositor sends an input method
            // event over that protocol and then spins the event loop until the client has
            // answered: every key would stop the whole shell for as long as the app takes
            // to handle it (a re-layout, a save, a garbage collection), and for good if the
            // app is itself waiting for the shell. Key events on the same protocol are not
            // answered, so the text goes out as one key event that carries it.
            InputContext.sendKeyClick(root._keyForText(text), text, 0)
            return
        }
        InputContext.commit(text)
    }
    function _qtKeys(): bool { return !engine.qtInputMethodEvents && engine.focusProtocol() === "qt" }
    // Qt key of a one-character text (Qt.Key_A ... are the upper-case Latin-1 codes).
    function _keyForText(text: var): var {
        if (text.length === 1) {
            var c = text.toUpperCase().charCodeAt(0)
            if (c >= 0x20 && c <= 0x7e)
                return c
        }
        return Qt.Key_unknown
    }
    function _deleteBackward(count: var, presses: var): void {
        if (target) {
            var s = target.selectionStart, e = target.selectionEnd
            if (s !== e) {
                target.remove(s, e)
                return
            }
            var c = target.cursorPosition
            var n = count > 0 ? count : 1
            if (c > 0)
                target.remove(Math.max(0, c - n), c)
            return
        }
        if (!panel.active)
            return
        // "Delete surrounding text" only where it is known to work: not on the Qt protocol
        // (it blocks, see _commit), and not before the client has shown that it reports the
        // text around its caret and agrees with us about it. A terminal never reports any
        // and ignores the request; the compositor may even still hold the previous client's
        // text. Backspace key presses work everywhere.
        if (count > 0 && !root._qtKeys() && engine.surroundingDeleteSafe()) {
            InputContext.commit("", -count, count)
        } else {
            for (var i = 0; i < Math.max(1, presses); ++i)
                InputContext.sendKeyClick(Qt.Key_Backspace, "", 0)
        }
    }
    function _key(key: var, modifiers: var): void {
        if (target) {
            _targetKey(key, modifiers)
            return
        }
        if (!panel.active)
            return
        // text-input-v3 has no key events: Qt's compositor commits a key's text as a string
        // and sends a key without text as a real keyboard key. Return must be the real key
        // there (a terminal, a GTK entry that activates on Return), not the string "\r".
        var text = key === Qt.Key_Return && engine.focusProtocol() !== "v3" ? "\r" : ""
        InputContext.sendKeyClick(key, text, modifiers)
    }
    function _targetKey(key: var, modifiers: var): void {
        var t = target
        var multi = t.lineCount !== undefined && (t.inputMethodHints & Qt.ImhMultiLine || t.wrapMode !== undefined && t.textFormat !== undefined)
        var extend = modifiers & Qt.ShiftModifier
        var pos = t.cursorPosition
        var anchor = t.selectionStart === pos ? t.selectionEnd : t.selectionStart
        var next = pos
        switch (key) {
        case Qt.Key_Return:
            if (multi)
                _commit("\n")
            else if (t.accepted)
                t.accepted()
            return
        case Qt.Key_Left: next = Math.max(0, pos - 1); break
        case Qt.Key_Right: next = Math.min(t.length, pos + 1); break
        case Qt.Key_Up:
        case Qt.Key_Down: {
            var r = t.cursorRectangle
            var y = key === Qt.Key_Up ? r.y - r.height / 2 : r.y + r.height * 1.5
            next = t.positionAt(r.x, y)
            break
        }
        default:
            return
        }
        if (extend)
            t.select(anchor, next)
        else
            t.cursorPosition = next
    }

    // ---- trackpad on in-process fields: move the caret to positionAt(start + offset)
    property point _trackStart
    property int _trackAnchor: 0
    property bool _trackExtend: false
    Connections {
        target: engine
        function onTrackpadChanged() {
            var t = root._textItem
            if (!t)
                return
            if (engine.trackpadActive && !root._trackExtend && !engine.trackpadExtend) {
                var r = t.cursorRectangle
                root._trackStart = Qt.point(r.x + r.width / 2, r.y + r.height / 2)
                root._trackAnchor = t.cursorPosition
            }
            if (engine.trackpadExtend && !root._trackExtend)
                root._trackAnchor = t.cursorPosition
            root._trackExtend = engine.trackpadExtend
        }
        function onTrackpadMoved() {
            var t = root._textItem
            if (!t || !engine.trackpadActive)
                return
            var p = t.positionAt(root._trackStart.x + engine.trackpadOffset.x, root._trackStart.y + engine.trackpadOffset.y)
            if (engine.trackpadExtend)
                t.select(root._trackAnchor, p)
            else
                t.cursorPosition = p
        }
    }

    // ---- self-typing end-to-end hook (TESSERA_KEYBOARD_SELFTYPE, inert unless set)
    property bool _selfTyped: false
    on_FieldActiveChanged: {
        // Once the field has had the keyboard for 300 ms without a break (a client's
        // text-input focus may bounce while its window is being activated).
        if (_fieldActive && !_selfTyped && engine.selfTypeText !== "")
            selfTypeTimer.restart()
        else if (!_fieldActive)
            selfTypeTimer.stop()
    }
    Timer {
        id: selfTypeTimer
        interval: 300
        onTriggered: {
            // An app view takes no input while its launch animation runs: wait for it.
            var it = root._focusItem
            if (it && it.inputEventsEnabled === false) {
                restart()
                return
            }
            root._selfTyped = true
            console.info("keyboard: self-typing " + JSON.stringify(engine.selfTypeText))
            var t0 = engine.monotonicMs()
            engine.typeText(engine.selfTypeText)
            var took = engine.monotonicMs() - t0
            console.info("keyboard: self-typing took " + took.toFixed(1) + " ms")
            if (engine.selfTypeMaxMs > 0 && took > engine.selfTypeMaxMs)
                console.info("keyboard: self-typing blocked the shell for " + took.toFixed(0) + " ms")
            if (engine.selfTypeLeft > 0) {
                root._leftsSent = 0
                caretTimer.start()
            }
        }
    }
    property int _leftsSent: 0
    Timer {
        id: caretTimer
        interval: 250
        repeat: true
        onTriggered: {
            if (root._leftsSent < engine.selfTypeLeft) {
                root._leftsSent++
                root._key(Qt.Key_Left, 0)
            } else {
                stop()
                engine.typeText("X")
            }
        }
    }

    // ---- sounds (original clicks, assets/sounds) and haptics
    function _playSound(kind: var): void {
        if (!clicksEnabled)
            return
        lastSound = kind
        soundCount++
        if (sounds.item)
            sounds.item.play(kind)
    }
    Loader {
        id: sounds
        // Mock sessions (tests, screenshots) never open an audio device.
        active: root.clicksEnabled && !Session.mock
        source: "KeySounds.qml"
    }

    // ---- presentation: slide up/down with KbMotion.present; fade under reduce motion
    SpringValue {
        id: heightSpring
        preset: KbMotion.present
        epsilon: 0.25
        Component.onCompleted: snapTo(engine.totalHeight)
    }
    Connections {
        target: engine
        function onLayoutChanged() {
            if (root._onScreen && !Motion.reduced)
                heightSpring.animateTo(engine.totalHeight, 0)
            else
                heightSpring.snapTo(engine.totalHeight)
        }
    }
    // 0 = resting on screen, 1 = fully below the screen edge.
    SpringValue {
        id: slide
        preset: KbMotion.present
        epsilon: 0.0005
        Component.onCompleted: snapTo(root._onScreen || Motion.reduced ? 0 : 1)
    }
    // Under reduce motion the panel stays in place (slide 0) and fades instead.
    on_OnScreenChanged: {
        if (Motion.reduced)
            slide.snapTo(0)
        else
            slide.animateTo(_onScreen ? 0 : 1, 0)
    }
    Connections {
        target: Motion
        function onReducedChanged() { slide.snapTo(Motion.reduced || root._onScreen ? 0 : 1) }
    }
    property real _fade: Motion.reduced ? (_onScreen ? 1 : 0) : 1
    Behavior on _fade { enabled: Motion.reduced; NumberAnimation { duration: KbMotion.reducedFade } }

    // ---- warm-up: the first show must not pay for building the panel's scene graph (key cap
    // and label nodes, glyph cache entries, the glyph shapes' geometry, the Material's capture
    // texture and blur pipelines; on the phone's GPU the shader pipelines alone take a few
    // frames). So once the slot is up and the shell has drawn a frame, the panel is drawn for
    // a couple of frames just below the screen edge, out of sight, and hidden again: its nodes
    // and the pipelines stay cached for the real show.
    readonly property bool warmedUp: _warmFrames >= KbMotion.warmupFrames
    property bool _warming: false
    property int _warmFrames: 0
    Connections {
        target: root.Window.window
        enabled: !root.warmedUp
        function onFrameSwapped() {
            if (!root._warming)
                root._warming = true            // the next frame draws the panel off screen
            else if (++root._warmFrames >= KbMotion.warmupFrames)
                root._warming = false
            if (root._warming)
                root.Window.window.update()     // an idle shell draws no frame by itself
        }
    }
    // Drawn off screen only while nothing wants the keyboard (a real show takes over).
    readonly property bool _warmDraw: _warming && !_present

    KeyboardView {
        id: view
        engine: engine
        emojiData: emojiData
        width: root.width
        height: heightSpring.value
        y: root._warmDraw ? root.height + Theme.spacing.xxl
                          : root.height - height + (height + Theme.spacing.xxl) * slide.value
        opacity: root._warmDraw ? 1 : root._fade
        // Warm-up draws at rest (below the screen) so the blur's pipelines get built.
        settled: root._warmDraw || (!slide.running && !heightSpring.running)
        visible: root._warmDraw || (slide.value < 0.999 && opacity > 0.001)
    }

    // ---- ShellState: written when the slide starts, with the target height.
    Binding { target: ShellState; property: "keyboardVisible"; value: root._present }
    Binding { target: ShellState; property: "keyboardHeight"; value: root._present ? engine.totalHeight : 0 }
}
