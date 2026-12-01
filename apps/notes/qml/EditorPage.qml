import QtQuick
import Tessera.Kit
import TesseraApp.Notes

// The editor: one markdown text, first line = title. Autosaves while typing; a note that was
// never typed into is not created, and one emptied by the user is deleted when leaving.
Page {
    id: page
    objectName: "editorPage"

    property string noteId: ""            // "" = new note, created on first text
    property string folderId: ""          // folder for a new note
    property alias text: edit.text
    readonly property alias editor: edit
    readonly property bool dirty: _dirty
    readonly property bool trashed: noteId !== "" && NoteStore.info(noteId).deleted > 0
    property string dateLong: NoteStore.nowLong()
    property var checks: []
    property bool _dirty: false
    property bool _loaded: false

    title: ""
    largeTitle: false
    backgroundColor: KitTheme.background
    flickable: flick

    // ---------------------------------------------------------------- editing helpers
    function applyEdit(e) {
        if (e === undefined || e.insert === undefined)
            return false
        if (e.end > e.start)
            edit.remove(e.start, e.end)
        if (e.insert !== "")
            edit.insert(e.start, e.insert)
        edit.select(e.selStart, e.selEnd)
        return true
    }
    function toggleBold() { applyEdit(NoteOps.toggleWrap(edit.text, edit.selectionStart, edit.selectionEnd, "**")) }
    function toggleItalic() { applyEdit(NoteOps.toggleWrap(edit.text, edit.selectionStart, edit.selectionEnd, "_")) }
    function toggleHeading() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "heading")) }
    function toggleBullet() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "bullet")) }
    function toggleChecklist() { applyEdit(NoteOps.toggleLine(edit.text, edit.selectionStart, edit.selectionEnd, "check")) }
    function toggleCheck(mark) { applyEdit(NoteOps.toggleCheckAt(edit.text, mark)) }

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
        if (noteId !== "")
            edit.text = NoteStore.body(noteId)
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

    Timer {
        id: focusTimer
        interval: 450          // after the push animation
        onTriggered: edit.forceActiveFocus()
    }
    Timer {
        id: saveTimer
        objectName: "saveTimer"
        interval: 500
        onTriggered: page.flush()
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
                    selectionColor: KitTheme.accent
                    selectedTextColor: Qt.color("white")
                    inputMethodHints: Qt.ImhMultiLine
                    readOnly: page.trashed
                    cursorDelegate: Rectangle {
                        width: 2
                        radius: 1
                        color: KitTheme.accent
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
                    accentColor: KitTheme.accent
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
                        text: "\u2022"
                        color: KitTheme.accent
                        font: KitTheme.body
                        elide: Text.ElideNone
                    }
                }

                // Round boxes over the invisible "- [ ] " markers.
                Repeater {
                    model: NoteOps.checklistItems(edit.text)
                    delegate: CheckCircle {
                        id: box
                        required property var modelData
                        objectName: "checkBox"
                        checked: modelData.checked
                        readonly property rect line: {
                            edit.contentHeight
                            edit.width
                            return edit.positionToRectangle(modelData.start)
                        }
                        x: edit.x - 12
                        y: edit.y + line.y
                        width: 44
                        height: line.height
                        onToggled: page.toggleCheck(modelData.mark)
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
        NavButton {
            objectName: "doneButton"
            visible: edit.activeFocus
            text: "Done"
            bold: true
            onClicked: {
                edit.focus = false
                page.flush()
            }
        },
        NavButton {
            objectName: "shareButton"
            visible: !edit.activeFocus
            iconName: "share"
            enabled: edit.text.trim() !== ""
            onClicked: shareSheet.open(edit.text)
        },
        NavButton {
            objectName: "moreButton"
            visible: !edit.activeFocus
            iconName: "ellipsis"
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
