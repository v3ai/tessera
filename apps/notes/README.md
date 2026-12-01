# Notes

Notes, checklists and ideas. Folders with counts, a notes list with pinned and date sections, search,
swipe actions, a long-press menu, a gallery (grid) view, and an editor with a keyboard format bar and
autosave. Original work (name, icon, copy); behaviour inspired by the reference platform's notes app.

Screenshots: `screens/` (light + dark; `folders`, `list`, `gallery`, `search`, `swipe`, `editor`, `editor-format`,
`editor-checklist`, `editor-editing` (Undo in the bar), `notes-selection`, `share`, `name-sheet`, `trash`, `menu`).
`apps/notes/shots.sh [name...]` regenerates the ones it lists.

Tint: yellow (`qml/NotesTheme.qml`: `tint` for glyphs, checklist circles, bullets, caret; `barTint`, a darker yellow
in light mode, for bar-button text; `selection` for the text selection wash). Folder rows show plain tinted glyphs
(`FolderRow.qml`).

## Screens

| Screen | File | What |
|--------|------|------|
| Folders | `qml/FoldersPage.qml` | All Notes, user folders (swipe: Delete / Rename), Recently Deleted; New Folder, compose |
| Notes | `qml/NotesListPage.qml` | list (`NoteListView` + `NoteRow` + `SwipeRow`) or gallery (`GridView` + `NoteCard`), search field in the header, count + compose bar, long-press menu, Move sheet, Share sheet |
| Editor | `qml/EditorPage.qml` | `TextEdit` with live markdown styling, round checklist boxes, format bar (heading, bold, italic, bullets, checklist), Undo/Redo bar buttons while editing, autosave, share, more (pin, move, clear checked, delete). The date line is the note's last-modified time |
| Sheets | `NameSheet`, `MoveSheet`, `ShareSheet` | folder name entry, "Move to" picker, share placeholder (copy works, other targets disabled) |

## Data

`$XDG_DATA_HOME/tessera/notes/` (default `~/.local/share/tessera/notes`):

```
<id>.md       the note body, plain markdown; first non-empty line is the title
index.json    { "version": 1,
                "folders": [{ "id", "name" }],
                "notes":   [{ "id", "folder", "pinned", "created", "modified", "deleted" }] }   (ms since epoch)
```

* Every change is written through immediately (`QSaveFile`, atomic). The editor autosaves 500 ms after the last
  keystroke, when the page is left, and when the app goes to the background.
* The index is rebuilt from the `.md` files when it is missing or damaged; `*.md` files dropped into the directory
  are adopted into the default folder. Entries whose file is gone are dropped. Ids must match `[A-Za-z0-9_-]{1,64}`.
* Folder `notes` ("Notes") always exists and cannot be renamed or deleted. Deleting a folder moves its notes to
  Recently Deleted. `deleted != 0` marks a note in Recently Deleted (restore or delete forever / empty).
* A new note is only created once it has text; a note the user empties is deleted when leaving the editor.
* Markdown subset: `# heading`, `**bold**`, `_italic_`, `- bullet`, `- [ ]` / `- [x]` checklist. Checklist markers are
  drawn as round boxes over the (transparent) marker text; the file stays plain markdown. The first marker character
  of a checklist line is set in a larger (invisible) font, which gives checklist lines a ~30 pt pitch without touching
  the document; circles sit 30 pt before the item text, centred on its first line, and their hit bands end half-way to
  the neighbouring items. Checked items keep their text unchanged.
* Undo: format commands and checkbox taps go through `NoteOps.applyToDocument()` (one `QTextCursor` edit block = one
  undo step); typing is one step until a 1 s pause, a newline or a caret jump (`NoteOps.breakUndoGroup()`). Undo puts
  a command's selection back.

`TESSERA_MOCK=1` (and screenshot mode): the store lives in a temporary directory seeded with 9 deterministic notes in
4 folders and a frozen clock (15 June 2026, 12:00); the real data is never touched. `NoteStore.resetMock()` re-seeds.

## Code

```
src/noteops.*              NoteOps (QML singleton): title/snippet, bold/italic wrap, heading/bullet/checklist line
                           toggles, Return continuation, checklist items; every edit is {start,end,insert,selStart,selEnd}
src/notestore.*            NoteStore (QML singleton + QAbstractListModel): files, index, folders, filter + search, sort,
                           sections; applies list changes as row remove/move/insert (no model reset)
src/markdownhighlighter.*  QSyntaxHighlighter on the TextEdit document
qml/                       pages and components listed above; SwipeRow / NoteListView are local copies of Kit
                           components with fixes (see docs/core-requests/kit-notes.md)
```

## Tests

`scripts/test.sh -L app.notes`

* `tests/tst_notestore.cpp` (33 checks): title/snippet extraction, line kinds; bold/italic wrap, unwrap (outside,
  inside, caret), single-line clamp; heading/bullet/checklist toggles over several lines and kind switching; Return
  continuation, split, end of list; checklist items, toggling, clear checked; create/save/reload, index JSON, rebuild
  from `.md` files and from a broken index, missing body file, bad ids, sort (pinned first, newest first), search
  (case-insensitive, all words), trash/restore/delete forever/empty, empty-note discard, folders (create, rename, move,
  delete, counts, persistence), clock-relative date text and sections, mock seed and reset.
* `tests/tst_notes.qml` (30 UI tests): folder counts, New Folder sheet, delete folder, open folder, pinned section
  first (also after a model change), search typing + empty state, swipe actions (trigger and real drag), long-press
  menu + delete, gallery toggle and open from a card, Recently Deleted restore, editor: lazy creation + autosave + list
  continuation, Return on an empty item, format bar (bold, checklist, bullet, heading, done), tapping a checkbox, emptying a
  note deletes it, share sheet copy, delete from the editor menu; date line = modified time (and "now" after a save),
  checklist hit bands disjoint at >= 28 pt pitch, a tap between items toggles the nearer one, the bouncy check fill,
  undo of a format command (one step, selection restored), undo of a checkbox tap, redo (button hidden when empty),
  typing groups break after a pause, selection colours.
* `app.notes.shot` (generated): starts the executable, fails on any QML warning.

## Known gaps / TODO

* No attachments, tables, drawings or scanned documents.
* No per-note "Edit date", no sort options, no folder reordering, no sub-folders, no locked notes.
* Pinned / swipe actions are trailing only (the Kit's `SwipeActions` has no leading actions).
* Share sheet is a placeholder (see core request 6). No sync: the notes directory is the only copy.
* List continuation relies on `Key_Return` events from the on-screen keyboard (core request 7).
* The Kit back button, search caret and swipe labels stay blue until the Kit has a per-app tint (core request 9).
* The view mode (list / gallery) is not remembered between runs.
* Text is not rich-text rendered inside the Gallery cards (plain preview of the first lines).
* Haptics are untested on a real device.
