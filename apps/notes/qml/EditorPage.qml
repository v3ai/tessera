import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// The editor: one markdown text, first line = title. Autosaves while typing; a note that was
// never typed into is not created, and one emptied by the user is deleted when leaving.
// Undo/Redo bar buttons drive the document's own undo stack: every format command and checkbox
// tap is one step (NoteOps.applyToDocument), typing groups break after a 1 s pause, a newline
// or a caret jump.
Page {
    id: page
    objectName: "editorPage"

    property string noteId: ""            // "" = new note, created on first text
    property string folderId: ""          // folder for a new note
    property alias text: edit.text
    readonly property alias editor: edit
    readonly property bool dirty: _dirty
    readonly property bool trashed: noteId !== "" && NoteStore.info(noteId).deleted > 0
    // The note's last-modified time ("now" only for a note that does not exist yet).
    property string dateLong: ""
    readonly property bool canUndo: edit.canUndo
    readonly property bool canRedo: edit.canRedo
    property bool _dirty: false
    property bool _loaded: false
    property int _lenAtCaret: 0
    readonly property bool caretInChecklist: {
        const t = edit.text
        const s = t.lastIndexOf("\n", edit.cursorPosition - 1) + 1
        return /^- \[[ xX]\] /.test(t.slice(s, s + 6))
    }

    title: ""
    largeTitle: false
    backgroundColor: KitTheme.background
    flickable: flick

    // ---------------------------------------------------------------- editing helpers
    // Applies a NoteOps edit as a single undo step and sets the selection it asks for.
    function applyEdit(e) {
        if (e === undefined || e.insert === undefined)
            return false
        const before = { text: edit.text, selStart: edit.selectionStart, selEnd: edit.selectionEnd }
        if (!NoteOps.applyToDocument(edit.textDocument, e))
            return false
        _remember(before)
        edit.select(e.selStart, e.selEnd)
        return true
    }
    // Selections before each command, so Undo can put the selection back (the document's undo
    // only restores the caret).
    property var _commandSelections: []
    function _remember(before) {
        const a = _commandSelections.slice(-30)
        a.push(before)
        _commandSelections = a
    }
    function _restoreSelection() {
        const a = _commandSelections
        if (a.length > 0 && a[a.length - 1].text === edit.text) {
            const s = a[a.length - 1]
            edit.select(s.selStart, s.selEnd)
            _commandSelections = a.slice(0, -1)
        }
    }
    function toggleBold() { applyEdit(NoteOps.toggleWrap(edit.text, edit.selectionStart, edit.selectionEnd, "**")) }
    function toggleItalic() { applyEdit(NoteOps.toggleWrap(edit.text, edit.selectionStart, edit.selectionEnd, "_")) }
    function toggleHeading() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "heading")) }
    function toggleBullet() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "bullet")) }
    function toggleChecklist() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "check")) }
    function toggleCheck(mark) {
        // Keep the caret where it was (a tap on a circle is not a caret move).
        const s = edit.selectionStart, e = edit.selectionEnd
        const before = { text: edit.text, selStart: s, selEnd: e }
        const ed = NoteOps.toggleCheckAt(edit.text, mark)
        if (ed.insert === undefined || !NoteOps.applyToDocument(edit.textDocument, ed))
            return
        _remember(before)
        edit.select(s, e)
    }
    function undo() {
        if (!edit.canUndo)
            return
        edit.undo()
        _restoreSelection()
        KitHaptics.selection()
    }
    function redo() {
        if (!edit.canRedo)
            return
        edit.redo()
        KitHaptics.selection()
    }

    // Writes the text to disk now (autosave timer, leaving the page, app going to background).
    function flush() {
        saveTimer.stop()
        if (!_dirty)
            return
        _dirty = false
        if (noteId === "") {
            if (edit.text.trim() === "")
                return
            noteId = NoteStore.createNote(folderId, edit.text)
        } else {
            NoteStore.setBody(noteId, edit.text)
        }
        dateLong = NoteStore.info(noteId).dateLong
    }
    // Leaving for good: save, and drop a note the user emptied.
    function finish() {
        flush()
        if (noteId !== "" && edit.text.trim() === "")
            NoteStore.removeIfEmpty(noteId)
    }

    function showMore() {
        const a = []
        const pinned = noteId !== "" && NoteStore.info(noteId).pinned
        a.push({ text: pinned ? "Unpin Note" : "Pin Note" })
        a.push({ text: "Move to…" })
        if (NoteOps.checkedCount(edit.text) > 0)
            a.push({ text: "Clear Checked Items" })
        a.push({ text: "Delete Note", destructive: true })
        moreSheet.actions = a
        moreSheet.present()
    }

    Component.onCompleted: {
        if (noteId !== "") {
            edit.text = NoteStore.body(noteId)
            dateLong = NoteStore.info(noteId).dateLong
        } else {
            dateLong = NoteStore.nowLong()
        }
        _lenAtCaret = edit.length
        _loaded = true
        _dirty = false
        if (noteId === "")
            focusTimer.start()
    }
    Component.onDestruction: finish()

    Connections {
        target: page.stack
        function onDepthChanged() {
            if (page.stack.currentPage !== page)
                page.finish()
        }
    }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive)
                page.flush()
        }
    }

    // Focus a new note once the push has settled (the keyboard must not fight the slide).
    Timer {
        id: focusTimer
        interval: 16
        repeat: true
        onTriggered: {
            if (page.stack && page.stack.busy)
                return
            stop()
            edit.forceActiveFocus()
        }
    }
    Timer {
        id: saveTimer
        objectName: "saveTimer"
        interval: 500
        onTriggered: page.flush()
    }
    // Typing is one undo step until a pause of 1 s.
    Timer {
        id: undoGroupTimer
        interval: 1000
        onTriggered: NoteOps.breakUndoGroup(edit.textDocument)
    }

    FontMetrics {
        id: bodyMetrics
        font: KitTheme.body
    }
    FontMetrics {
        id: liftMetrics       // the enlarged invisible marker character of checklist lines
        font.family: KitTheme.body.family
        font.pixelSize: 25
    }

    // Geometry of the checklist circles: centre of each item's first text line, the x where its
    // text starts, and a hit band that ends half-way to the neighbouring items.
    readonly property var checkGeometry: {
        edit.contentHeight
        edit.width
        const items = NoteOps.checklistItems(edit.text)
        const centre = liftMetrics.descent + bodyMetrics.ascent - bodyMetrics.height / 2
        const out = []
        for (let i = 0; i < items.length; ++i) {
            const it = items[i]
            const r = edit.positionToRectangle(it.start)
            const t = edit.positionToRectangle(Math.min(it.start + 6, edit.length))
            out.push({ mark: it.mark, checked: it.checked, text: edit.text.slice(it.start + 6, edit.text.indexOf("\n", it.start) < 0 ? edit.length : edit.text.indexOf("\n", it.start)),
                       cy: r.y + r.height - centre, textX: t.x })
        }
        const reach = 22
        for (let i = 0; i < out.length; ++i) {
            const c = out[i].cy
            out[i].top = i > 0 ? Math.max(c - reach, (out[i - 1].cy + c) / 2) : c - reach
            out[i].bottom = i + 1 < out.length ? Math.min(c + reach, (c + out[i + 1].cy) / 2) : c + reach
        }
        return out
    }

    // ---------------------------------------------------------------- content
    Flickable {
        id: flick
        objectName: "editorFlick"
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.height
        bottomMargin: formatBar.visible ? formatBar.height + KitTheme.spacing.s : KitTheme.safeBottom
        boundsBehavior: Flickable.DragAndOvershootBounds
        flickableDirection: Flickable.VerticalFlick
        clip: true
        interactive: contentHeight > height

        function ensureCaretVisible() {
            const r = edit.cursorRectangle
            const top = col.y + textBox.y + r.y
            const bottom = top + r.height
            const viewTop = contentY + topMargin
            const viewBottom = contentY + height - bottomMargin
            if (top - 8 < viewTop)
                contentY = top - 8 - topMargin
            else if (bottom + 8 > viewBottom)
                contentY = bottom + 8 - height + bottomMargin
        }

        Column {
            id: col
            width: flick.width
            KitText {
                objectName: "editorDate"
                width: parent.width
                height: 28
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: page.dateLong
                font: KitTheme.caption1
                color: KitTheme.secondaryLabel
            }
            Item {
                id: textBox
                width: parent.width
                height: Math.max(edit.implicitHeight + KitTheme.spacing.xl, flick.height - flick.topMargin - flick.bottomMargin - 28)

                TextEdit {
                    id: edit
                    objectName: "editorText"
                    x: KitTheme.margin
                    y: KitTheme.spacing.xs
                    width: parent.width - 2 * KitTheme.margin
                    height: Math.max(implicitHeight, parent.height - KitTheme.spacing.xs)
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: KitTheme.label
                    font: KitTheme.body
                    // A tint wash behind label-coloured text: the hidden checklist markers stay
                    // invisible (an opaque block with white text would reveal them).
                    selectionColor: NotesTheme.selection
                    selectedTextColor: KitTheme.label
                    inputMethodHints: Qt.ImhMultiLine
                    readOnly: page.trashed
                    cursorDelegate: Item {
                        id: caret
                        // Checklist lines are taller than the text: keep the caret text-sized,
                        // sitting on the text's baseline.
                        readonly property bool lifted: page.caretInChecklist && height > bodyMetrics.height + 4
                        readonly property real textHeight: lifted ? bodyMetrics.height + 2 : height
                        Rectangle {
                            width: 2
                            radius: 1
                            height: caret.textHeight
                            y: caret.lifted ? caret.height - liftMetrics.descent - bodyMetrics.ascent - 1 : 0
                            color: NotesTheme.tint
                        }
                    }
                    property string _prev: ""
                    property bool _keyEnter: false
                    property bool _fixing: false
                    onTextChanged: {
                        if (!page._loaded)
                            return
                        // Fallback for input methods (on-screen keyboards) that insert "\n"
                        // without a Return key event: continue the list from the text change.
                        if (!_fixing && !_keyEnter && text.length === _prev.length + 1
                                && cursorPosition > 0 && text.charAt(cursorPosition - 1) === "\n") {
                            const at = cursorPosition - 1
                            const before = _prev
                            if (text === before.slice(0, at) + "\n" + before.slice(at)) {
                                const lineStart = before.lastIndexOf("\n", at - 1) + 1
                                const kind = NoteOps.lineKind(before.slice(lineStart, at))
                                if (kind !== "" && kind !== "plain" && kind !== "heading") {
                                    const e = NoteOps.enter(before, at)
                                    if (e !== undefined && e.insert !== undefined) {
                                        _fixing = true
                                        remove(at, at + 1)
                                        page.applyEdit(e)
                                        _fixing = false
                                    }
                                }
                            }
                        }
                        _prev = text
                        page._dirty = true
                        saveTimer.restart()
                        undoGroupTimer.restart()
                    }
                    onCursorPositionChanged: {
                        // A caret jump (tap elsewhere) closes the typing group.
                        if (page._loaded && length === page._lenAtCaret)
                            NoteOps.breakUndoGroup(textDocument)
                        page._lenAtCaret = length
                    }
                    onCursorRectangleChanged: flick.ensureCaretVisible()
                    Keys.onPressed: (ev) => {
                        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                            edit._keyEnter = true
                            if (page.applyEdit(NoteOps.enter(edit.text, edit.cursorPosition)))
                                ev.accepted = true
                            Qt.callLater(() => edit._keyEnter = false)
                        }
                    }
                }
                MarkdownHighlighter {
                    document: edit.textDocument
                    cursorPosition: edit.cursorPosition
                    dimColor: KitTheme.secondaryLabel
                    accentColor: NotesTheme.tint
                    baseSize: 17
                    titleSize: 28
                }

                // Real bullet glyphs over the (transparent) "- " markers.
                Repeater {
                    model: {
                        const out = []
                        const lines = edit.text.split("\n")
                        let pos = 0
                        for (let i = 0; i < lines.length; ++i) {
                            if (/^[-*+] /.test(lines[i]) && !/^- \[[ xX]\] /.test(lines[i]))
                                out.push(pos)
                            pos += lines[i].length + 1
                        }
                        return out
                    }
                    delegate: KitText {
                        required property int modelData
                        objectName: "bulletGlyph"
                        readonly property rect line: {
                            edit.contentHeight
                            edit.width
                            return edit.positionToRectangle(Math.min(modelData, edit.length))
                        }
                        x: edit.x + line.x
                        y: edit.y + line.y
                        height: line.height
                        verticalAlignment: Text.AlignVCenter
                        text: "•"
                        color: NotesTheme.tint
                        font: KitTheme.body
                        elide: Text.ElideNone
                    }
                }

                // Round boxes over the invisible "- [ ] " markers: 22 pt circle centred on the
                // item's first text line, 30 pt before the text; 44 pt wide hit band clipped
                // half-way to the neighbours so a tap between two items toggles the nearer one.
                Repeater {
                    // A count model keeps the delegates alive across edits, so a toggle animates.
                    model: page.checkGeometry.length
                    delegate: CheckCircle {
                        required property int index
                        readonly property var geo: page.checkGeometry[index] || ({ checked: false, text: "", textX: 0, top: 0, bottom: 0, cy: 0, mark: -1 })
                        objectName: "checkBox"
                        checked: geo.checked
                        label: geo.text
                        x: edit.x + geo.textX - 30 + 11 - width / 2
                        y: edit.y + geo.top
                        width: 44
                        height: geo.bottom - geo.top
                        discCenterY: geo.cy - geo.top
                        onToggled: page.toggleCheck(geo.mark)
                    }
                }
            }
        }
    }

    // Pull-to-dismiss would fight scrolling; the keyboard goes with the chevron or Done.
    FormatBar {
        id: formatBar
        objectName: "formatBar"
        anchors.bottom: parent.bottom
        visible: edit.activeFocus && !page.trashed
        formats: NoteOps.activeFormats(edit.text, edit.selectionStart, edit.selectionEnd)
        onHeading: page.toggleHeading()
        onBold: page.toggleBold()
        onItalic: page.toggleItalic()
        onBullet: page.toggleBullet()
        onChecklist: page.toggleChecklist()
        onDone: edit.focus = false
    }

    trailing: [
        GlyphButton {
            objectName: "undoButton"
            visible: edit.activeFocus
            path: "M9 14L4 9l5-5M4 9h10.5a5.5 5.5 0 0 1 0 11H11"
            enabled: edit.canUndo
            Accessible.name: qsTr("Undo")
            onClicked: page.undo()
        },
        GlyphButton {
            objectName: "redoButton"
            visible: edit.activeFocus && edit.canRedo
            path: "M15 14l5-5-5-5M20 9H9.5a5.5 5.5 0 0 0 0 11H13"
            Accessible.name: qsTr("Redo")
            onClicked: page.redo()
        },
        NavButton {
            objectName: "shareButton"
            iconName: "share"
            tint: NotesTheme.barTint
            enabled: edit.text.trim() !== ""
            onClicked: shareSheet.open(edit.text)
        },
        NavButton {
            objectName: "doneButton"
            visible: edit.activeFocus
            text: "Done"
            bold: true
            tint: NotesTheme.barTint
            onClicked: {
                edit.focus = false
                page.flush()
            }
        },
        NavButton {
            objectName: "moreButton"
            visible: !edit.activeFocus
            iconName: "ellipsis"
            tint: NotesTheme.barTint
            onClicked: page.showMore()
        }
    ]

    // ---------------------------------------------------------------- overlays
    ShareSheet {
        id: shareSheet
        objectName: "shareSheet"
        anchors.fill: parent
    }
    MoveSheet {
        id: moveSheet
        objectName: "moveSheet"
        anchors.fill: parent
    }
    ActionSheet {
        id: moreSheet
        objectName: "moreSheet"
        anchors.fill: parent
        onTriggered: (i) => {
            const label = actions[i].text
            if (label === "Pin Note" || label === "Unpin Note") {
                page.flush()
                if (page.noteId !== "")
                    NoteStore.togglePinned(page.noteId)
            } else if (label.startsWith("Move")) {
                page.flush()
                if (page.noteId !== "")
                    moveSheet.open(page.noteId)
            } else if (label === "Clear Checked Items") {
                page.applyEdit(NoteOps.clearChecked(edit.text))
            } else if (label === "Delete Note") {
                page._dirty = false
                if (page.noteId !== "")
                    NoteStore.trash(page.noteId)
                KitHaptics.notification(KitHaptics.Warning)
                page.stack.pop()
            }
        }
    }
}
