// KitTextInteraction - touch text interaction for a TextInput / TextEdit (spec 2.16-2.19):
// caret with blink, tap / double / triple tap, long-press caret drag, caret drag, selection
// handles, loupe, edit menu, keep-caret-visible scrolling. KitTextField and KitTextArea use it;
// put it inside any editor as its last child to get the same behaviour:
//
//   TextEdit { id: ed; selectByMouse: false; cursorDelegate: Item {} ...
//       KitTextInteraction { editor: ed; multiLine: true; flickable: myFlickable } }
//
// The mouse follows the touch model too (drag scrolls, long press / double click select).
// objectNames: "caret", "selectionStartHandle", "selectionEndHandle", "loupe", "editMenu".
import QtQuick
import QtQuick.Window

Item {
    id: ti
    property Item editor: parent
    // The scroller that keeps the caret visible and scrolls during drags (own or the page's).
    property Flickable flickable: null
    property bool multiLine: false
    property bool readOnly: false
    property bool secure: false
    property bool selectable: true
    property color tint: KitTheme.accent
    property color backgroundColor: KitTheme.background
    property bool shareEnabled: false
    property var extraActions: []           // [{id, text}] appended to the selection menu
    // Top of the area the menu may use, in window coordinates (status bar, nav bar...).
    property real menuSafeTop: KitTheme.safeTop
    signal shareRequested(string text)
    signal actionTriggered(string id)

    readonly property bool hasSelection: editor ? editor.selectionStart !== editor.selectionEnd : false
    readonly property bool focused: editor ? editor.activeFocus : false
    readonly property bool caretVisible: caretItem.visible
    readonly property bool caretBlinking: _blinking
    readonly property bool handlesVisible: startHandle.visible && endHandle.visible
    readonly property string dragMode: _mode          // "", "caret", "start", "end"
    readonly property alias loupe: loupeItem
    readonly property alias menu: menuItem
    readonly property alias caret: caretItem

    anchors.fill: parent

    // Local tokens (spec 2.16-2.19; estimates are marked there).
    readonly property QtObject metrics: QtObject {
        readonly property real caretWidth: 2
        readonly property int blinkDelay: 500
        readonly property int blinkHalf: 500
        readonly property int blinkFade: KitMotion.reduced ? 0 : 100
        readonly property int doubleTapMs: 300
        readonly property real doubleTapSlop: 20
        readonly property int longPressMs: 500
        readonly property real caretHit: 22
        readonly property real dragStart: 4
        readonly property real panSlop: 10
        readonly property real raise: 30
        readonly property real edge: 24
        readonly property real maxScrollSpeed: 600
        readonly property real visibleMargin: 8
        readonly property real knob: 10
        readonly property real handleHit: 22
        readonly property real selectionAlphaLight: 0.25
        readonly property real selectionAlphaDark: 0.35
        readonly property int menuReturnMs: 150
    }
    readonly property color selectionColor: Qt.rgba(tint.r, tint.g, tint.b,
        KitTheme.dark ? metrics.selectionAlphaDark : metrics.selectionAlphaLight)

    // ------------------------------------------------------------------ text helpers
    function _isWordChar(c) {
        if (c === undefined || c === "")
            return false
        return c.toLowerCase() !== c.toUpperCase() || /[0-9_'À-ɏ]/.test(c)
    }
    function _isSpace(c) { return c === " " || c === "\t" || c === " " }
    // The word (or run of spaces) at position `pos`; the word to the left when pos ends one.
    function wordRange(pos) {
        var t = editor.text
        var i = pos
        if (!_isWordChar(t[i]) && _isWordChar(t[i - 1]))
            i = pos - 1
        var test = _isWordChar(t[i]) ? _isWordChar : (_isSpace(t[i]) ? _isSpace : null)
        if (!test)
            return { start: pos, end: pos }
        var s = i, e = i
        while (s > 0 && test(t[s - 1]))
            --s
        while (e < t.length && test(t[e]))
            ++e
        return { start: s, end: e }
    }
    function paragraphRange(pos) {
        var t = editor.text
        var s = t.lastIndexOf("\n", Math.max(0, pos - 1))
        s = pos > 0 && s >= 0 && s < pos ? s + 1 : (t[pos - 1] === "\n" ? pos : 0)
        if (s < 0) s = 0
        var e = t.indexOf("\n", pos)
        return { start: s, end: e < 0 ? t.length : e }
    }
    // Tap inside a word: the nearer of its two ends.
    function _snapToWord(pos) {
        var t = editor.text
        if (!(_isWordChar(t[pos - 1]) && _isWordChar(t[pos])))
            return pos
        var r = wordRange(pos)
        return pos - r.start <= r.end - pos ? r.start : r.end
    }
    function _posAt(x, y) {
        var p = editor.positionAt(x, y)
        return Math.max(0, Math.min(editor.text.length, p))
    }
    function _lineY(y) {
        if (multiLine)
            return y
        var c = editor.cursorRectangle
        return c.y + c.height / 2
    }
    function _rect(pos) {
        // Dependencies so bindings follow layout and scrolling.
        editor.cursorRectangle; editor.text; editor.width; editor.height
        return editor.positionToRectangle(pos)
    }
    readonly property rect startRect: editor ? _rect(editor.selectionStart) : Qt.rect(0, 0, 0, 0)
    readonly property rect endRect: editor ? _rect(editor.selectionEnd) : Qt.rect(0, 0, 0, 0)

    // ------------------------------------------------------------------ caret
    property bool _blinking: false
    function _activity() {
        _blinking = false
        caretItem.opacity = 1
        blinkDelay.restart()
    }
    Timer { id: blinkDelay; interval: ti.metrics.blinkDelay; onTriggered: ti._blinking = true }
    Connections {
        target: ti.editor
        function onTextChanged() { ti._activity(); if (!ti._ownEdit) ti.closeMenu() }
        function onCursorPositionChanged() { ti._activity(); ti._queueEnsureVisible() }
        function onActiveFocusChanged() {
            ti._activity()
            if (!ti.editor.activeFocus) {
                ti.closeMenu()
                ti._cancelDrag()
            } else {
                ti._queueEnsureVisible()
            }
        }
        function onHeightChanged() { ti._queueEnsureVisible() }
    }

    Rectangle {
        id: caretItem
        objectName: "caret"
        readonly property rect r: ti.editor ? ti.editor.cursorRectangle : Qt.rect(0, 0, 0, 0)
        x: r.x + r.width / 2 - width / 2
        y: r.y
        width: ti.metrics.caretWidth
        height: r.height
        radius: width / 2
        color: ti.tint
        visible: ti.focused && !ti.hasSelection && !ti.readOnly
        SequentialAnimation on opacity {
            running: ti._blinking && caretItem.visible
            loops: Animation.Infinite
            alwaysRunToEnd: false
            PauseAnimation { duration: ti.metrics.blinkHalf - ti.metrics.blinkFade }
            NumberAnimation { to: 0; duration: ti.metrics.blinkFade }
            PauseAnimation { duration: ti.metrics.blinkHalf - ti.metrics.blinkFade }
            NumberAnimation { to: 1; duration: ti.metrics.blinkFade }
        }
    }

    // ------------------------------------------------------------------ handles
    component Handle: Item {
        id: h
        property bool atStart: true
        property rect r
        readonly property real k: ti.metrics.knob
        x: r.x - width / 2
        y: atStart ? r.y - k / 2 : r.y
        width: k
        height: r.height + k / 2
        visible: ti.hasSelection && (ti.focused || ti.readOnly) && ti.selectable
        Rectangle {
            x: (parent.width - width) / 2
            y: h.atStart ? h.k / 2 : 0
            width: ti.metrics.caretWidth
            height: h.r.height
            color: ti.tint
        }
        Rectangle {
            objectName: "knob"
            width: h.k
            height: width
            radius: width / 2
            y: h.atStart ? 0 : h.r.height - h.k / 2
            color: ti.tint
        }
    }
    Handle { id: startHandle; objectName: "selectionStartHandle"; atStart: true; r: ti.startRect }
    Handle { id: endHandle; objectName: "selectionEndHandle"; atStart: false; r: ti.endRect }

    // ------------------------------------------------------------------ gestures
    property string _mode: ""             // active drag: "caret", "start", "end"
    property string _pending: ""          // pressed on the caret / a handle, not moved yet
    property bool _longPress: false
    property bool _consumed: false
    property bool _moved: false
    property point _press: Qt.point(0, 0)
    property point _finger: Qt.point(0, 0)
    property point _offset: Qt.point(0, 0)
    property real _lastTapTime: 0
    property point _lastTap: Qt.point(-1000, -1000)
    property int _taps: 0
    property bool _ownEdit: false

    function _dist(a, b) { return Math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)) }
    function _near(p, r, atStart) {
        // 44 pt hit area around the knob, extended over the bar.
        var knobY = atStart ? r.y : r.y + r.height
        var top = Math.min(knobY - metrics.handleHit, r.y)
        var bottom = Math.max(knobY + metrics.handleHit, r.y + r.height)
        return Math.abs(p.x - r.x) <= metrics.handleHit && p.y >= top && p.y <= bottom
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.topMargin: -ti.metrics.knob
        anchors.bottomMargin: -ti.metrics.knob
        enabled: ti.editor !== null && (ti.selectable || !ti.readOnly)
        cursorShape: Qt.IBeamCursor
        scrollGestureEnabled: false
        function local(m) { return area.mapToItem(ti.editor, m.x, m.y) }

        onPressed: (m) => {
            var p = local(m)
            var now = Date.now()
            ti._taps = (now - ti._lastTapTime <= ti.metrics.doubleTapMs && ti._dist(p, ti._lastTap) <= ti.metrics.doubleTapSlop)
                    ? ti._taps + 1 : 1
            ti._press = p
            ti._finger = p
            ti._moved = false
            ti._consumed = false
            ti._longPress = false
            ti._pending = ""
            if (ti.hasSelection && (ti.focused || ti.readOnly) && ti.selectable && ti._taps === 1) {
                if (ti._near(p, ti.endRect, false)) {
                    ti._pending = "end"
                    ti._offset = Qt.point(ti.endRect.x - p.x, ti.endRect.y + ti.endRect.height / 2 - p.y)
                } else if (ti._near(p, ti.startRect, true)) {
                    ti._pending = "start"
                    ti._offset = Qt.point(ti.startRect.x - p.x, ti.startRect.y + ti.startRect.height / 2 - p.y)
                }
            } else if (ti.focused && !ti.readOnly && !ti.hasSelection && ti._taps === 1) {
                var c = ti.editor.cursorRectangle
                if (ti._dist(p, Qt.point(c.x, c.y + c.height / 2)) <= ti.metrics.caretHit)
                    ti._pending = "caret"
            }
            // Caret and handle drags keep the finger; everything else may become a scroll.
            area.preventStealing = ti._pending !== ""
            if (ti._pending === "")
                longPress.restart()
        }
        onPositionChanged: (m) => {
            var p = local(m)
            ti._finger = p
            if (!ti._moved && ti._dist(p, ti._press) > ti.metrics.dragStart) {
                ti._moved = true
                if (ti._pending !== "") {
                    ti._mode = ti._pending
                    ti._pending = ""
                    ti._suspendMenu()
                    ti._showLoupe()
                }
            }
            if (ti._dist(p, ti._press) > ti.metrics.panSlop && ti._mode === "")
                longPress.stop()
            if (ti._mode !== "")
                ti._dragTo(p)
        }
        onReleased: (m) => {
            longPress.stop()
            autoScroll.stop()
            var p = local(m)
            var mode = ti._mode
            ti._mode = ""
            ti._pending = ""
            area.preventStealing = false
            if (mode !== "") {
                loupeItem.hide()
                if (mode === "caret" && ti._longPress)
                    ti.showMenu()
                else if (mode !== "caret")
                    ti.showMenu()
                ti._lastTapTime = 0
                return
            }
            if (ti._consumed || ti._moved) {
                ti._lastTapTime = 0
                return
            }
            ti._lastTapTime = Date.now()
            ti._lastTap = p
            ti._tap(p, ti._taps)
        }
        onCanceled: ti._cancelDrag()
    }

    Timer {
        id: longPress
        interval: ti.metrics.longPressMs
        onTriggered: ti._startLongPress()
    }

    function _cancelDrag() {
        longPress.stop()
        autoScroll.stop()
        if (_mode !== "")
            loupeItem.hide()
        _mode = ""
        _pending = ""
        area.preventStealing = false
    }

    function _focus() {
        if (!editor.activeFocus)
            editor.forceActiveFocus()
        if (!readOnly)
            Qt.inputMethod.show()
    }

    function _tap(p, count) {
        if (!selectable && readOnly)
            return
        var pos = _posAt(p.x, _lineY(p.y))
        if (count >= 3) {
            _focus()
            var pr = paragraphRange(pos)
            editor.select(pr.start, pr.end)
            showMenu()
            return
        }
        if (count === 2) {
            _focus()
            var r = wordRange(pos)
            if (r.end > r.start) {
                editor.select(r.start, r.end)
                showMenu()
            }
            return
        }
        if (readOnly) {
            editor.deselect()
            closeMenu()
            return
        }
        if (!editor.activeFocus) {
            _focus()
            editor.cursorPosition = multiLine ? _snapToWord(pos) : editor.text.length
            closeMenu()
            return
        }
        Qt.inputMethod.show()
        if (hasSelection) {
            editor.cursorPosition = pos
            closeMenu()
            return
        }
        var c = editor.cursorRectangle
        if (_dist(p, Qt.point(c.x, c.y + c.height / 2)) <= metrics.caretHit) {
            if (menuItem.shown)
                closeMenu()
            else
                showMenu()
            return
        }
        editor.cursorPosition = _snapToWord(pos)
        closeMenu()
    }

    function _startLongPress() {
        if (_moved || !editor)
            return
        if (readOnly) {
            if (!selectable)
                return
            var r = wordRange(_posAt(_press.x, _lineY(_press.y)))
            if (r.end > r.start) {
                editor.select(r.start, r.end)
                KitHaptics.selection()
                showMenu()
            }
            _consumed = true
            return
        }
        _focus()
        editor.deselect()
        _longPress = true
        _mode = "caret"
        area.preventStealing = true
        editor.cursorPosition = _posAt(_press.x, _lineY(_press.y))
        KitHaptics.selection()
        _suspendMenu()
        _showLoupe()
    }

    function _dragTo(p) {
        if (_mode === "caret") {
            var y = multiLine && _moved ? p.y - metrics.raise : _lineY(p.y)
            editor.cursorPosition = _posAt(p.x, y)
        } else if (_mode === "start" || _mode === "end") {
            var q = Qt.point(p.x + _offset.x, multiLine ? p.y + _offset.y : _lineY(p.y))
            var pos = _posAt(q.x, q.y)
            var s = editor.selectionStart, e = editor.selectionEnd
            // Never empty, never crossing: the dragged end stops one character from the other.
            if (_mode === "start") {
                pos = Math.min(pos, e - 1)
                if (pos !== s)
                    editor.select(e, pos)
            } else {
                pos = Math.max(pos, s + 1)
                if (pos !== e)
                    editor.select(s, pos)
            }
        }
        _updateLoupe()
        _checkAutoScroll(p)
    }

    // ---- auto-scroll near the visible edges while dragging
    property real _scrollSpeed: 0          // pt/s, signed
    function _checkAutoScroll(p) {
        var depth = 0
        if (multiLine && flickable) {
            var fp = editor.mapToItem(flickable, p.x, p.y)
            if (fp.y < metrics.edge)
                depth = -(metrics.edge - Math.max(0, fp.y))
            else if (fp.y > flickable.height - metrics.edge)
                depth = metrics.edge - Math.max(0, flickable.height - fp.y)
        } else if (!multiLine) {
            if (p.x < metrics.edge)
                depth = -(metrics.edge - Math.max(0, p.x))
            else if (p.x > editor.width - metrics.edge)
                depth = metrics.edge - Math.max(0, editor.width - p.x)
        }
        _scrollSpeed = Math.max(-1, Math.min(1, depth / metrics.edge)) * metrics.maxScrollSpeed
        if (_scrollSpeed !== 0 && !autoScroll.running)
            autoScroll.start()
        else if (_scrollSpeed === 0)
            autoScroll.stop()
    }
    property real _charCarry: 0
    Timer {
        id: autoScroll
        interval: 16
        repeat: true
        onTriggered: {
            if (ti._mode === "") { stop(); return }
            var dt = interval / 1000
            if (ti.multiLine && ti.flickable) {
                var f = ti.flickable
                var minY = f.originY - f.topMargin
                var maxY = Math.max(minY, f.originY + f.contentHeight + f.bottomMargin - f.height)
                var before = f.contentY
                f.contentY = Math.max(minY, Math.min(maxY, f.contentY + ti._scrollSpeed * dt))
                var moved = f.contentY - before
                if (moved === 0) { stop(); return }
                // The finger stays put on screen: in content coordinates it moved with the scroll.
                ti._finger = Qt.point(ti._finger.x, ti._finger.y + moved)
                ti._press = Qt.point(ti._press.x, ti._press.y + moved)
                ti._dragTo(ti._finger)
            } else if (!ti.multiLine) {
                // Single line: step the dragged position by characters (about 10 pt each).
                ti._charCarry += ti._scrollSpeed * dt / 10
                var step = ti._charCarry > 0 ? Math.floor(ti._charCarry) : Math.ceil(ti._charCarry)
                if (step === 0)
                    return
                ti._charCarry -= step
                var ed = ti.editor
                if (ti._mode === "caret")
                    ed.cursorPosition = Math.max(0, Math.min(ed.text.length, ed.cursorPosition + step))
                else if (ti._mode === "end")
                    ed.select(ed.selectionStart, Math.max(ed.selectionStart + 1, Math.min(ed.text.length, ed.selectionEnd + step)))
                else
                    ed.select(ed.selectionEnd, Math.min(ed.selectionEnd - 1, Math.max(0, ed.selectionStart + step)))
                ti._updateLoupe()
            }
        }
    }

    // ------------------------------------------------------------------ hosted layers
    function _host() {
        var w = Window.window
        if (!w)
            return ti
        return w.overlay ? w.overlay : w.contentItem
    }
    function _attach(item) {
        var h = _host()
        if (item.parent !== h) {
            item.parent = h
            item.anchors.fill = h
        }
        item.z = 1000
    }

    KitLoupe {
        id: loupeItem
        background: ti.backgroundColor
    }
    function _loupePoint() {
        if (_mode === "start")
            return startRect
        if (_mode === "end")
            return endRect
        return editor.cursorRectangle
    }
    function _showLoupe() {
        _attach(loupeItem)
        var r = _loupePoint()
        loupeItem.show(editor, r.x, r.y, r.height)
    }
    function _updateLoupe() {
        if (!loupeItem.shown)
            return
        var r = _loupePoint()
        loupeItem.follow(editor, r.x, r.y, r.height)
    }

    // ------------------------------------------------------------------ edit menu
    property bool _menuWanted: false
    KitEditMenu {
        id: menuItem
        onTriggered: (id) => ti.perform(id)
        onPressedOutside: (p) => {
            var q = menuItem.mapToItem(ti, p.x, p.y)
            if (!ti.contains(q))
                ti.closeMenu()
        }
    }

    function menuEntries() {
        var items = []
        var t = editor.text
        var canPaste = !readOnly && KitClipboard.hasText
        var allSelected = hasSelection && editor.selectionStart === 0 && editor.selectionEnd === t.length
        if (secure) {
            if (canPaste)
                items.push({ id: "paste", text: "Paste" })
            return items
        }
        if (!hasSelection) {
            if (readOnly)
                return items
            if (t.length > 0) {
                items.push({ id: "select", text: "Select" })
                items.push({ id: "selectAll", text: "Select All" })
            }
            if (canPaste)
                items.push({ id: "paste", text: "Paste" })
            return items
        }
        if (!readOnly)
            items.push({ id: "cut", text: "Cut" })
        items.push({ id: "copy", text: "Copy" })
        if (canPaste)
            items.push({ id: "paste", text: "Paste" })
        if (!allSelected)
            items.push({ id: "selectAll", text: "Select All" })
        if (shareEnabled)
            items.push({ id: "share", text: "Share…" })
        for (var i = 0; i < extraActions.length; ++i)
            items.push(extraActions[i])
        return items
    }

    function _menuGeometry() {
        var top, bottom, cx
        if (hasSelection) {
            var s = startRect, e = endRect
            top = s.y
            bottom = e.y + e.height
            cx = Math.abs(s.y - e.y) < 1 ? (s.x + e.x) / 2 : editor.width / 2
        } else {
            var c = editor.cursorRectangle
            top = c.y
            bottom = c.y + c.height
            cx = c.x
        }
        var host = menuItem.parent
        // Only the visible part of the selection counts.
        if (flickable) {
            var vTop = flickable.mapToItem(editor, 0, 0).y
            var vBottom = flickable.mapToItem(editor, 0, flickable.height).y
            top = Math.max(top, vTop)
            bottom = Math.min(bottom, vBottom)
        }
        var a = editor.mapToItem(host, cx, top)
        var b = editor.mapToItem(host, cx, bottom)
        var safe = host.mapFromItem(null, 0, menuSafeTop).y
        return { cx: a.x, top: a.y, bottom: b.y, safeTop: Math.max(0, safe) }
    }
    function showMenu() {
        if (!selectable || !editor)
            return
        var list = menuEntries()
        if (list.length === 0) {
            closeMenu()
            return
        }
        _attach(menuItem)
        _menuWanted = true
        var g = _menuGeometry()
        menuItem.visibleTop = g.safeTop
        menuItem.openAt(list, g.cx, g.top, g.bottom)
    }
    function closeMenu() {
        _menuWanted = false
        menuReturn.stop()
        menuItem.close()
    }
    // Hidden during drags and scrolls, back when they end (if still wanted).
    function _suspendMenu() {
        menuReturn.stop()
        menuItem.close()
    }
    Timer {
        id: menuReturn
        interval: ti.metrics.menuReturnMs
        onTriggered: if (ti._menuWanted && ti._mode === "" && (ti.hasSelection || ti.focused)) ti.showMenu()
    }
    Connections {
        target: ti.flickable
        function onMovingChanged() {
            if (ti.flickable.moving) {
                if (menuItem.shown)
                    ti._suspendMenu()
            } else if (ti._menuWanted) {
                menuReturn.restart()
            }
        }
        function onContentYChanged() {
            if (menuItem.shown) {
                var g = ti._menuGeometry()
                menuItem.moveTo(g.cx, g.top, g.bottom)
            }
        }
        function onHeightChanged() { ti._queueEnsureVisible() }
    }

    function _edit(fn) {
        _ownEdit = true
        fn()
        _ownEdit = false
    }
    function perform(id) {
        var ed = editor
        switch (id) {
        case "cut":
            KitClipboard.text = ed.selectedText
            _edit(() => ed.remove(ed.selectionStart, ed.selectionEnd))
            closeMenu()
            break
        case "copy":
            KitClipboard.text = ed.selectedText
            closeMenu()
            break
        case "paste": {
            var t = KitClipboard.text
            if (!multiLine)
                t = t.replace(/[\r\n]+/g, " ")
            var at = ed.selectionStart
            _edit(() => {
                if (ed.selectionStart !== ed.selectionEnd)
                    ed.remove(ed.selectionStart, ed.selectionEnd)
                ed.insert(at, t)
            })
            ed.cursorPosition = at + t.length
            closeMenu()
            break
        }
        case "select": {
            var pos = ed.cursorPosition
            var r = wordRange(pos)
            // No word here: the word before the caret.
            var i = pos
            while (r.end <= r.start || !_isWordChar(ed.text[r.start])) {
                if (i <= 0)
                    break
                --i
                r = wordRange(i)
            }
            if (r.end > r.start)
                ed.select(r.start, r.end)
            showMenu()
            break
        }
        case "selectAll":
            ed.selectAll()
            showMenu()
            break
        case "share":
            shareRequested(ed.selectedText)
            closeMenu()
            break
        default:
            actionTriggered(id)
            closeMenu()
        }
    }

    // ------------------------------------------------------------------ keep the caret visible
    function _queueEnsureVisible() {
        if (focused && _mode === "")
            ensureTimer.restart()
    }
    Timer { id: ensureTimer; interval: 0; onTriggered: ti.ensureCaretVisible() }
    SpringAnimation {
        id: scrollSpring
        property: "contentY"
        readonly property var _p: KitMotion.qtSpring(KitMotion.smooth)
        spring: _p.spring
        damping: _p.damping
        epsilon: 0.25
    }
    // Scroll the flickable (own or the page's) minimally so the caret plus 8 pt is visible.
    function ensureCaretVisible() {
        var f = flickable
        if (!f || !editor || !focused)
            return
        if (f.dragging || f.flicking)
            return
        var c = hasSelection ? endRect : editor.cursorRectangle
        var p = editor.mapToItem(f.contentItem, c.x, c.y)
        var top = p.y - metrics.visibleMargin
        var bottom = p.y + c.height + metrics.visibleMargin
        var cy = scrollSpring.running ? scrollSpring.to : f.contentY
        var target = cy
        if (top < cy)
            target = top
        else if (bottom > cy + f.height)
            target = bottom - f.height
        var minY = f.originY - f.topMargin
        var maxY = Math.max(minY, f.originY + f.contentHeight + f.bottomMargin - f.height)
        target = Math.max(minY, Math.min(maxY, target))
        if (Math.abs(target - f.contentY) < 0.5)
            return
        if (KitMotion.reduced) {
            scrollSpring.stop()
            f.contentY = target
            return
        }
        scrollSpring.target = f
        scrollSpring.to = target
        scrollSpring.restart()
    }
}
