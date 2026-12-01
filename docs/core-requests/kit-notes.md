# Kit requests from the Notes app

Everything below has a local workaround in `apps/notes/qml/`; switch over once the Kit has it.

## 1. SwipeActions: TypeError when a row is destroyed (bug)

`SwipeActions.qml` binds `height: parent.height` (the action `Row`, its delegates) and `width: parent.width`
(`holder`). When the row is destroyed (model reset or removal, page pop) `parent` becomes `null` first and
every binding logs `TypeError: Cannot read property 'height' of null`, which fails every app test.

Fix: guard with `parent ? parent.height : 0` (lines 64, 74, 106). Also hide the action `Row` while
`revealed` is ~0 (`visible: root.revealed > 0.5`): at rest the right-most action shows as a thin sliver behind the
rounded corners of the first/last row of an inset card.

Local copy: `apps/notes/qml/SwipeRow.qml`.

## 2. GroupedListView: wrong section headers after a model reset (bug)

With `section.delegate` (Qt 6.10), a `beginResetModel()` leaves the header items stale: the first header is
missing and the following ones are shifted by one (e.g. "Pinned" gone, "Today" above the pinned rows).
`ListView.section` / `previousSection` (attached) stay correct, so drawing the header inside the first cell of a
section avoids it. Models that change often (search-as-you-type, autosave) hit this immediately.

Proposed: render the header in the first cell of each section (what `NoteListView` does) instead of
`section.delegate`. Local copy: `apps/notes/qml/NoteListView.qml` (same API: `rowDelegate`, `sectionProperty`).

## 3. GroupedListView / ListView: keep keyboard focus in a `header` text field

When rows are removed, `ListView` makes a delegate its current item and gives it active focus, which steals focus
from a `SearchField` in the list header (typing "gro" stops after "gr"). Setting `currentIndex: -1` and
`keyNavigationEnabled: false` on the view avoids it. Proposed: default both in `GroupedListView`.

## 4. NavButton: `iconPath`

`NavButton` only knows `iconName` from `KitIcons.js`. Notes needs a grid glyph (gallery view), a bullet list and a
checklist glyph. Proposed: `property string iconPath` (24 x 24 SVG path, wins over `iconName`) like `KitIcon.path`,
plus an `active` state (tinted rounded square behind the icon, for toggles). Local: `GlyphButton.qml`.

New glyphs for `KitIcons.js`: `grid` (`M4 4h6v6H4z M14 4h6v6h-6z M4 14h6v6H4z M14 14h6v6h-6z`), `pin`
(`M12 17v5 M8 3h8l-1 7 3 4H6l3-4z`), `checklist`, `bullet-list`, `bold`, `italic`.

## 5. Text editing components

The Kit has no multi-line editor. Notes ships its own (`EditorPage.qml`: `TextEdit` + a `QSyntaxHighlighter`
based markdown styling in `src/markdownhighlighter.*`, a keyboard format bar `FormatBar.qml`, round checklist boxes
`CheckCircle.qml`) and a one-line field sheet (`NameSheet.qml`). Other apps (Messages, Mail, Reminders) will want:

* `TextField` (single line, placeholder, clear button, inset-grouped row variant),
* `TextArea` (multi-line with caret-follow in a Flickable: `ensureCaretVisible`),
* `KeyboardToolbar` (docks above the on-screen keyboard; needs the keyboard-aware inset already listed in the Kit's
  open gaps; Notes shrinks its bottom padding with `Qt.inputMethod.visible`),
* `CheckCircle` (round checkbox).

## 6. Shell: share service (placeholder in the UI)

The share sheet only offers "Copy as text"; "Send to device" and "Send by mail" are disabled rows. A shell-level
share service (`org.tessera.Share`: offer text/file + mime type, return the chosen target) would let every app
fill the sheet. Not blocking.

## 7. Shell: Return key from the on-screen keyboard

The editor continues bullet / checklist items on `Key_Return` / `Key_Enter` (`Keys.onPressed`). This relies on the
on-screen keyboard delivering Return as a key event (squeekboard does) rather than committing a `"\n"` string
through text-input. If the shell's keyboard module commits text, list continuation will not trigger on device;
please confirm which one it sends.

## Token requests (literals removed from the app)

- `KitTheme.onAccent` (white-on-accent for selected glyphs, check marks, swipe action labels). Notes uses `Qt.color("white")` meanwhile.
- Font tokens with a bold/medium weight variant at 15 and 19 px (FormatBar labels use `title3.pixelSize - 1`).
- Per-app persisted settings (Notes keeps its list/gallery choice in `<notes root>/view-mode`).
- Gallery (GridView) section headers, to show a Pinned section in the gallery; a leading swipe action in `SwipeRow`.

## 8. Undo-aware text edits (for a Kit TextArea)

Notes applies every format command and checkbox tap through `NoteOps.applyToDocument(textDocument, edit)`
(C++, `QTextCursor` inside `beginEditBlock()/endEditBlock()`), so remove + insert are ONE undo step, and closes the
typing group after a 1 s pause or a caret jump with `NoteOps.breakUndoGroup()` (clears `QTextDocument::modified`,
the flag Qt's undo merging keys on). A Kit `TextArea` should offer the same: `applyEdit({start, end, insert,
selStart, selEnd})` as one step, Undo/Redo bar buttons bound to `canUndo` / `canRedo`, and a selection colour
token (`KitTheme.textSelection`: translucent tint behind label-coloured text; an opaque fill with white text
reveals any transparent markup).

## 9. Per-app tint

Notes' tint is yellow (spec apps-productivity 2.2): glyphs and checklist circles `KitTheme.yellow`, bar-button
text a darkened yellow (`#C99A00` light). Local: `qml/NotesTheme.qml` (`tint`, `barTint`, `selection`), every
`NavButton` in the app sets `tint: NotesTheme.barTint`. Not reachable from the app: the Page back button, the
`SearchField` caret and Cancel, `SwipeActions` labels. Proposed (spec task KIT-1): `AppWindow.tint` read by those.

## 10. ListRow: plain glyph instead of a coloured tile

Folder rows show a plain 24 pt glyph in the tint (no tile). `ListRow` only draws the coloured tile. Proposed:
`iconStyle: "tile" | "plain"` (plain = glyph in `iconColor`, same text inset). Local: `qml/FolderRow.qml` covers the
tile with the glyph.
